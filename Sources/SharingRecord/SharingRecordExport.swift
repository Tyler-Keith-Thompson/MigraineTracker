public import Foundation

/// The record as one JSON document a person can keep or show someone: when it was exported, then
/// each item with where it went, its kind, when it was sent and the JSON object it was sent as.
///
/// ```json
/// {
///   "exported" : "2026-12-24T10:00:00.000Z",
///   "items" : [
///     {
///       "destination" : "PostHog",
///       "kind" : "usageEvent",
///       "sent" : "2026-12-24T09:58:12.345Z",
///       "sentJSON" : { "event" : "$screen", ... }
///     }
///   ]
/// }
/// ```
///
/// An item of a kind not sent as JSON (performance data, sent as OTLP protobuf; see
/// ``SharedItem/Kind/isRecordedAsSent``) goes as `sentValues`, the values it was sent with as JSON,
/// in place of `sentJSON`, with `sentAs` naming the encoding it went in:
///
/// ```json
/// {
///   "destination" : "Axiom",
///   "kind" : "performanceData",
///   "sent" : "2026-12-24T09:59:00.000Z",
///   "sentAs" : "OTLP protobuf",
///   "sentValues" : { "resource" : { ... }, "spans" : [ ... ] }
/// }
/// ```
///
/// An item whose bytes aren't a JSON object (none the app records) goes as `sentText`, the bytes
/// as UTF-8 (in base64 when they aren't text), in place of `sentJSON` or `sentValues`.
public enum SharingRecordExport {
    /// The document holding `items`, exported at `exportedAt`, pretty printed with sorted keys.
    ///
    /// - Parameters:
    ///   - items: The items, in the order they are to be listed.
    ///   - exportedAt: When the record was exported.
    /// - Returns: The document as UTF-8 JSON.
    /// - Complexity: O(*n*) in the size of the items.
    public static func json(of items: [SharedItem], exportedAt: Date) -> Data {
        let document: [String: Any] = [
            "exported": exportedAt.exportTimestamp,
            "items": items.map(\.exported)
        ]
        // Every value above is a string, an array or a dictionary of them, or what
        // JSONSerialization read, so the document is always valid JSON and the fallback never runs.
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard JSONSerialization.isValidJSONObject(document),
              let json = try? JSONSerialization.data(withJSONObject: document, options: options)
        else {
            return Data("{}".utf8)
        }
        return json
    }

    /// The name the exported file goes by.
    public static let fileName = "Headfront shared data.json"
}

extension SharedItem {
    /// The item as the export lists it.
    fileprivate var exported: [String: Any] {
        var exported: [String: Any] = [
            "destination": destination.name,
            "kind": kind.rawValue,
            "sent": sentAt.exportTimestamp
        ]
        if let object = try? JSONSerialization.jsonObject(with: json), object is [String: Any] {
            if kind.isRecordedAsSent {
                exported["sentJSON"] = object
            } else {
                exported["sentValues"] = object
                exported["sentAs"] = "OTLP protobuf"
            }
        } else {
            exported["sentText"] = String(bytes: json, encoding: .utf8) ?? json.base64EncodedString()
        }
        return exported
    }
}

extension Date {
    /// The time in ISO 8601, in UTC, with milliseconds.
    fileprivate var exportTimestamp: String {
        formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}
