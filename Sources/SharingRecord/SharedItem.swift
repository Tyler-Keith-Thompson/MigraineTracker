public import Foundation

/// One item Headfront sent off the device, as it went: where it went, what kind of item it was,
/// when it was sent and its JSON.
///
/// ``json`` is the item's own object from the body the destination took: one event of a PostHog
/// batch, one entry of an Axiom ingest, the body of one feature flag check. Performance data goes
/// to Axiom in OpenTelemetry's protobuf encoding, so its ``json`` holds the same values written as
/// JSON instead (``Kind/isRecordedAsSent``). An item is recorded only once the destination answered
/// that it took it.
public struct SharedItem: Sendable, Equatable, Codable, Identifiable {
    /// Identifies the item on this device: the record it was sent for, when its destination may
    /// take it again, so the record keeps it once; otherwise drawn at random. It isn't sent as this
    /// member, though an item's JSON may carry the same value.
    public let id: UUID
    /// Where the item went.
    public let destination: Destination
    /// What kind of item it was.
    public let kind: Kind
    /// When the destination took it.
    public let sentAt: Date
    /// The item's JSON object: as it was sent, or, for a kind that isn't sent as JSON, the values
    /// sent written as JSON (``Kind/isRecordedAsSent``).
    public let json: Data

    /// The record of an item sent to `destination` at `sentAt` as `json`.
    ///
    /// - Parameters:
    ///   - id: Identifies the item: the identifier of the record it was sent for, or a new one by
    ///     default.
    ///   - destination: Where the item went.
    ///   - kind: What kind of item it was.
    ///   - sentAt: When the destination took it.
    ///   - json: The item's JSON object, as it was sent, or the values sent written as JSON.
    public init(id: UUID = UUID(), destination: Destination, kind: Kind, sentAt: Date, json: Data) {
        self.id = id
        self.destination = destination
        self.kind = kind
        self.sentAt = sentAt
        self.json = json
    }

    /// A service Headfront sends items to.
    public enum Destination: String, Sendable, Codable, CaseIterable {
        /// PostHog, which takes the usage events and answers the feature flag checks.
        case postHog
        /// Axiom, which takes the log lines of what went wrong and the performance data.
        case axiom

        /// The service's name, as its own site writes it.
        public var name: String {
            switch self {
            case .postHog: "PostHog"
            case .axiom: "Axiom"
            }
        }
    }

    /// A kind of item Headfront sends.
    public enum Kind: String, Sendable, Codable, CaseIterable {
        /// A usage event: a screen opened, a setting picked.
        case usageEvent
        /// A line the app logged when something went wrong.
        case logLine
        /// How long the app's own work took and how often it failed: one export of traces or of
        /// metrics to Axiom.
        case performanceData
        /// A request for the feature flags PostHog evaluates.
        case flagCheck

        // Performance data goes as OTLP protobuf, which would show as base64; the record keeps its
        // values as JSON instead, built from the same values the encoder wrote.
        /// Whether an item's ``SharedItem/json`` is the JSON exactly as it was sent; false for
        /// performance data, sent as protobuf and recorded as JSON with the same values.
        public var isRecordedAsSent: Bool {
            self != .performanceData
        }
    }
}

extension SharedItem {
    /// The item's JSON, pretty printed with its keys sorted, or as UTF-8 text when it isn't
    /// JSON, or in base64 when it isn't text either.
    public var prettyJSON: String {
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let object = try? JSONSerialization.jsonObject(with: json, options: .fragmentsAllowed),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: options.union(.fragmentsAllowed))
        else {
            return String(bytes: json, encoding: .utf8) ?? json.base64EncodedString()
        }
        return String(bytes: pretty, encoding: .utf8) ?? ""
    }
}
