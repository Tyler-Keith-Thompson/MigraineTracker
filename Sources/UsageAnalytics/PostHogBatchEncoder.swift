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
// under the anonymous identifier it was tracked under (AnonymousIDTimeline) rather than its session,
// the session going as `$session_id` alone; only the app's version and the system's name and version are sent of the context, never
// the bundle identifier, the device's model or type, the locale or the network; `$lib` names this
// encoder; and a screen view is PostHog's own `$screen`. Rejected: the PostHog iOS SDK, which
// captures on its own (taps, screens, app opens), sends the device's details and records sessions,
// none of which the person agreed to, behind Traffluent's consent rather than inside it.
/// The `BatchEncoder` of PostHog's batch capture API (`POST /batch/`): each batch as one JSON body
/// of the project's token and an object for each record, every event anonymous.
///
/// Each event object holds `distinct_id` (the anonymous identifier the event was tracked under, from
/// the install's ``AnonymousIDTimeline``, lowercase), `event` (the
/// event's name; `$screen` for a screen view), `properties`, `timestamp` (ISO 8601 in UTC, with
/// milliseconds) and `uuid` (the record's identifier, lowercase, the same when it is sent again).
/// `properties` holds the event's own, read through the tracking plan, then:
///
/// - `$process_person_profile: false`, so PostHog makes no person profile, and
///   `$geoip_disable: true`, so it adds no location from the request's address;
/// - `$lib`, ``library``;
/// - `$session_id`, the record's session, when it has one and the session hadn't begun by the time
///   the identifier before the event's stopped being used (``AnonymousIDTimeline/Period/carries(session:)``);
/// - `$app_version`, `$os_name` and `$os_version`, when the record's context holds them;
/// - `$screen_name`: a screen view's screen, or the screen any other event was tracked on.
///
/// A record it can't write is left out and the rest are sent: one tracked under no anonymous
/// identifier, one the plan doesn't describe, one whose event name starts with `$`, one holding a
/// value JSON can't, one whose timestamp has no ISO 8601 form, and one too large for PostHog to store.
///
/// Each event of a request PostHog answers with a 2xx is noted in the ``TakenEvents`` the encoder is
/// given, as it was written into the request, for the destination to record.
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

    private let envelope: JSONEnvelope
    private let reader: PropertyReader
    private let anonymousIDs: AnonymousIDStore
    private let taken: TakenEvents
    private let limit: BatchLimit

    /// An encoder of the events `plan` describes, for the PostHog project of `projectToken`.
    ///
    /// - Parameters:
    ///   - projectToken: The project's public token (`phc_...`).
    ///   - plan: The tracking plan every record's event is read through.
    ///   - anonymousIDs: The install's anonymous identifiers, read once a batch.
    ///   - taken: Where each event PostHog takes is noted, as it was written.
    ///   - limit: The most each request holds; ``batchLimit``, PostHog's, by default.
    init(
        projectToken: String,
        plan: TrackingPlan,
        anonymousIDs: AnonymousIDStore,
        taken: TakenEvents,
        limit: BatchLimit = PostHogBatchEncoder.batchLimit
    ) {
        envelope = JSONEnvelope(["api_key": .string(projectToken)], arrayMember: "batch")
        reader = PropertyReader(plan: plan)
        self.anonymousIDs = anonymousIDs
        self.taken = taken
        self.limit = limit
    }

    // HTTPDestination calls this for a 2xx alone, which outcome(of:for:) always reads as delivered,
    // so each event noted is one PostHog took; the destination records them once its receive
    // returns. Each event's JSON is what requests(for:) wrote for its record, and it is noted only
    // when the request's body is exactly those, joined in the envelope, so what is recorded is the
    // bytes PostHog took.
    /// Notes each event of `request`, which PostHog took, as it was written into the request.
    func didReceive(_ response: HTTPTransportResponse, for request: EncodedRequest) {
        guard let written = taken.written(for: request.recordIDs), envelope.body(of: written).body == request.body.body else {
            Self.logger.notice("A request PostHog took isn't what was written for its records, so its events aren't recorded")
            return
        }
        let sentAt = Date()
        taken.took(zip(request.recordIDs, written).map { recordID, json in
            SharedItem(id: recordID, destination: .postHog, kind: .usageEvent, sentAt: sentAt, json: Data(json.utf8))
        })
    }

    /// `batch` as the requests PostHog takes, each within the encoder's limit, with the records left
    /// out of them.
    ///
    /// - Parameter batch: Records of tracked events, oldest first.
    /// - Returns: The requests, none when no record can be written, and each record left out, with
    ///   why.
    /// - Complexity: O(*n* log *n*) in the batch's size, for sorting each object's members.
    func requests(for batch: [EventRecord]) -> BatchRequests<PostHogEncodingError> {
        // Read once a batch; each record goes under the identifier of the time it was tracked.
        let timeline = anonymousIDs.timeline
        let taken = taken
        return limit.requests(for: batch, in: envelope) { record throws(PostHogEncodingError) in
            guard let period = timeline.period(at: record.timestamp), let id = period.id else {
                throw .noAnonymousID
            }
            let json = try json(of: record, distinctID: id.uuidString.lowercased(), period: period)
            // As BatchLimit writes it into the request: the same value, made minified the same way.
            taken.wrote(json.minified, for: record.id)
            return json
        } oversized: { byteCount in
            .oversized(byteCount: byteCount)
        }
    }

    private func json(of record: EventRecord, distinctID: String, period: AnonymousIDTimeline.Period) throws(PostHogEncodingError) -> JSON {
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
        properties.merge(record.postHogContext(in: period)) { _, context in context }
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
    /// The PostHog properties of the context the record, tracked in `period`, carries: its session,
    /// unless it may have gone under an earlier identifier, the app's version and the system's name
    /// and version, each one it holds.
    fileprivate func postHogContext(in period: AnonymousIDTimeline.Period) -> [String: JSON] {
        var properties: [String: JSON] = [:]
        if let session = context[SessionKey.self], period.carries(session: session) {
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
