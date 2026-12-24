import Events
import Foundation
import HTTPDestinations
import JSONValues
import os
import PropertyJSON
import SharingRecord
import TrackingPlans

// Copied from Traffluent's Examples/Sources/PostHogEncoding (0.0.130), which the library ships as
// example code to copy rather than as a product, then changed for the app: every event goes out
// under the install's AnonymousID rather than its session, the session going as `$session_id`
// alone; only the app's version and the system's name and version are sent of the context, never
// the bundle identifier, the device's model or type, the locale or the network; `$lib` names this
// encoder; and a screen view is PostHog's own `$screen`. Rejected: the PostHog iOS SDK, which
// captures on its own (taps, screens, app opens), sends the device's details and records sessions,
// none of which the person agreed to, behind Traffluent's consent rather than inside it.
/// The `BatchEncoder` of PostHog's batch capture API (`POST /batch/`): each batch as one JSON body
/// of the project's token and an object for each record, every event anonymous.
///
/// Each event object holds `distinct_id` (the install's ``AnonymousID``, lowercase), `event` (the
/// event's name; `$screen` for a screen view), `properties`, `timestamp` (ISO 8601 in UTC, with
/// milliseconds) and `uuid` (the record's identifier, lowercase, the same when it is sent again).
/// `properties` holds the event's own, read through the tracking plan, then:
///
/// - `$process_person_profile: false`, so PostHog makes no person profile, and
///   `$geoip_disable: true`, so it adds no location from the request's address;
/// - `$lib`, ``library``;
/// - `$session_id`, the record's session, when it has one;
/// - `$app_version`, `$os_name` and `$os_version`, when the record's context holds them;
/// - `$screen_name`: a screen view's screen, or the screen any other event was tracked on.
///
/// A record it can't write is left out and the rest are sent: one the plan doesn't describe, one
/// whose event name starts with `$`, one holding a value JSON can't, one whose timestamp has no ISO
/// 8601 form, and one too large for PostHog to store.
///
/// Each request PostHog answers with a 2xx is recorded, event by event, as it was sent, in the
/// record of what was shared the encoder is given.
struct PostHogBatchEncoder: BatchEncoder {
    typealias Failure = PostHogEncodingError

    /// No status beyond the 408, 429 and 5xx that `HTTPDestination` retries for every encoder.
    static let transientStatuses: Set<TransientStatus> = []

    /// What `$lib` names: the client that sent the events.
    static let library = "headfront-traffluent"

    /// The name Traffluent's screen view goes by (`ScreenViewed.name`), named here rather than
    /// through its type, which would bring SwiftUI into this module.
    static let screenViewed = "ScreenViewed"

    /// PostHog's limits on one request: 10,000,000 bytes of body and 1,000,000 bytes of one event.
    static let batchLimit = (try? BatchLimit(maximumRecordCount: .max, maximumByteCount: 10_000_000, maximumRecordByteCount: 1_000_000)) ?? .unlimited

    private static let logger = Logger(subsystem: "UsageAnalytics", category: "PostHogBatchEncoder")

    // PostHog's 200 body is the same whether or not it stores the events, so there is nothing in it
    // to read.
    /// Every 2xx answer counts as delivered.
    static func outcome(of response: HTTPTransportResponse, for request: EncodedRequest) -> ResponseOutcome {
        .delivered
    }

    // What every event carries beside its own properties, in the words Settings shows; the tests
    // read every member the encoder writes against this.
    /// What each member PostHog reads, or Headfront adds to every event, means.
    static let memberMeanings: [String: String] = [
        "event": "The event's name, as PostHog keeps it.",
        "distinct_id": """
            Your anonymous ID: drawn at random on this device, never your name or the device's. Starting a new one, or \
            turning sharing off, replaces it.
            """,
        "timestamp": "When it happened, in UTC.",
        "uuid": "Identifies this event, so PostHog keeps it once if it's sent again.",
        "$session_id": "Identifies one stretch of using Headfront, drawn at random and kept only in memory.",
        "$app_version": "Headfront's version and build.",
        "$os_name": "The system's name.",
        "$os_version": "The system's version.",
        "$screen_name": "The screen it happened on.",
        "$lib": "The code that sent it.",
        "$process_person_profile": "false: PostHog makes no profile of you.",
        "$geoip_disable": "true: PostHog doesn't work out where you are from the connection."
    ]

    private static let recordingLogger = Logger(subsystem: "UsageAnalytics", category: "PostHogBatchEncoder.Recording")

    private let envelope: JSONEnvelope
    private let reader: PropertyReader
    private let anonymousID: AnonymousID
    private let limit: BatchLimit
    private let sharingRecord: any SharingRecordStore

    /// An encoder of the events `plan` describes, for the PostHog project of `projectToken`.
    ///
    /// - Parameters:
    ///   - projectToken: The project's public token (`phc_...`).
    ///   - plan: The tracking plan every record's event is read through.
    ///   - anonymousID: The install's identifier, read once a batch.
    ///   - sharingRecord: Where each event PostHog takes is recorded as it was sent.
    ///   - limit: The most each request holds; ``batchLimit``, PostHog's, by default.
    init(
        projectToken: String,
        plan: TrackingPlan,
        anonymousID: AnonymousID,
        sharingRecord: any SharingRecordStore,
        limit: BatchLimit = PostHogBatchEncoder.batchLimit
    ) {
        envelope = JSONEnvelope(["api_key": .string(projectToken)], arrayMember: "batch")
        reader = PropertyReader(plan: plan)
        self.anonymousID = anonymousID
        self.sharingRecord = sharingRecord
        self.limit = limit
    }

    // Here rather than once receive(_:) returns, which follows a dropped batch too: HTTPDestination
    // calls this for a 2xx alone, which outcome(of:for:) always reads as delivered, so each event
    // recorded is one PostHog took. The body's own events, as sent, not the records they came from.
    // The write runs on its own, as this must return promptly; the record keeps what it can't write
    // yet in memory for its next call.
    /// Records each event of `request`, which PostHog took, as it was sent.
    func didReceive(_ response: HTTPTransportResponse, for request: EncodedRequest) {
        let items = Self.sharedItems(sentIn: request.body.body, at: Date())
        guard !items.isEmpty else { return }
        let sharingRecord = sharingRecord
        Task {
            do {
                try await sharingRecord.record(items).execute()
            } catch {
                Self.recordingLogger.notice("Recording what PostHog took failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Each event of the batch `body`, as it was sent at `sentAt`.
    ///
    /// - Parameters:
    ///   - body: A body this encoder wrote: the token and a `batch` of event objects.
    ///   - sentAt: When PostHog took it.
    /// - Returns: An item for each event object, its JSON as it was sent less nothing; none for a
    ///   body that isn't such a batch.
    static func sharedItems(sentIn body: Data, at sentAt: Date) -> [SharedItem] {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let batch = object["batch"] as? [Any]
        else {
            return []
        }
        return batch.compactMap { event in
            guard JSONSerialization.isValidJSONObject(event),
                  let json = try? JSONSerialization.data(withJSONObject: event, options: [.sortedKeys, .withoutEscapingSlashes])
            else {
                return nil
            }
            return SharedItem(destination: .postHog, kind: .usageEvent, sentAt: sentAt, json: json)
        }
    }

    /// `batch` as the requests PostHog takes, each within the encoder's limit, with the records left
    /// out of them.
    ///
    /// - Parameter batch: Records of tracked events, oldest first.
    /// - Returns: The requests, none when no record can be written, and each record left out, with
    ///   why.
    /// - Complexity: O(*n* log *n*) in the batch's size, for sorting each object's members.
    func requests(for batch: [EventRecord]) -> BatchRequests<PostHogEncodingError> {
        // Read once a batch, so every event of a request goes out under the same identifier.
        let distinctID = anonymousID.current().uuidString.lowercased()
        return limit.requests(for: batch, in: envelope) { record throws(PostHogEncodingError) in
            try json(of: record, distinctID: distinctID)
        } oversized: { byteCount in
            .oversized(byteCount: byteCount)
        }
    }

    private func json(of record: EventRecord, distinctID: String) throws(PostHogEncodingError) -> JSON {
        var properties: [String: JSON]
        do {
            // Never a Sensitive value: PostHog is a vendor's store, whatever the record reveals.
            properties = try reader.properties(of: record, includingSensitiveValues: false)
        } catch {
            throw PostHogEncodingError(error)
        }
        guard !record.name.hasPrefix("$") else {
            throw .reservedEventName(name: record.name)
        }
        let timestamp: String
        do {
            timestamp = try record.timestamp.iso8601Timestamp
        } catch {
            throw .unrepresentableTimestamp
        }
        // PostHog reads $-prefixed properties as settings ($set, $process_person_profile), and a
        // `distinct_id` property as the identity.
        for key in properties.keys.sorted() where key.isReservedByPostHog {
            Self.logger.notice(
                """
                Left property \(key, privacy: .public) out of a record of \(record.name, privacy: .public): \
                PostHog reads the name as identity or a setting
                """
            )
            properties[key] = nil
        }
        let event: String
        if record.name == Self.screenViewed {
            event = "$screen"
            properties["$screen_name"] = properties.removeValue(forKey: "screen")
        } else {
            event = record.name
            if let screen = record.context[ScreenKey.self] {
                properties["$screen_name"] = .string(screen)
            }
        }
        // Written after the event's own, so none of them can replace these.
        properties.merge(record.postHogContext) { _, context in context }
        properties["$lib"] = .string(Self.library)
        properties["$process_person_profile"] = .boolean(false)
        properties["$geoip_disable"] = .boolean(true)
        return .object([
            "distinct_id": .string(distinctID),
            "event": .string(event),
            "properties": .object(properties),
            "timestamp": .string(timestamp),
            "uuid": .string(record.deduplicationID)
        ])
    }
}

extension String {
    /// Whether PostHog reads a property of this name as identity or a setting.
    fileprivate var isReservedByPostHog: Bool {
        hasPrefix("$") || self == "distinct_id"
    }
}

extension EventRecord {
    /// The PostHog properties of the context the record carries: its session, the app's version and
    /// the system's name and version, each one it holds.
    fileprivate var postHogContext: [String: JSON] {
        var properties: [String: JSON] = [:]
        if let session = context[SessionKey.self] {
            properties["$session_id"] = .string(session.uuidString.lowercased())
        }
        if let version = context[ApplicationKey.self]?.version {
            properties["$app_version"] = .string(version)
        }
        if let operatingSystem = context[OperatingSystemKey.self] {
            properties["$os_name"] = .string(operatingSystem.name)
            properties["$os_version"] = .string(operatingSystem.version)
        }
        return properties
    }
}

extension PostHogEncodingError {
    /// The reason the property reader gave, as this encoder's.
    fileprivate init(_ error: PropertyReadingError) {
        switch error {
        case .unknownEvent(let name, let version): self = .unknownEvent(name: name, version: version)
        case .notEncodable(let name): self = .notEncodable(name: name)
        case .unrepresentableValue(let event, let property): self = .unrepresentableValue(event: event, property: property)
        }
    }
}
