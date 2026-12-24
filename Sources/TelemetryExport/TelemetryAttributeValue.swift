import Telemetry

/// One attribute a span or a metric point is sent with: a key ``TelemetryAttribute`` lists, and its
/// value.
struct TelemetryAttributeValue: Hashable, Sendable {
    /// The attribute's key, one of ``TelemetryAttribute``'s raw values.
    let key: String
    /// Its value.
    let value: String

    // The one gate every attribute passes: a key the list doesn't hold never leaves the device,
    // whatever the code that set it, and the order is the key's, so equal sets compare equal.
    /// The attributes of `pairs` whose keys ``TelemetryAttribute`` lists, sorted by key, the last
    /// value given for a key kept.
    static func allowed(_ pairs: [(String, String)]) -> [TelemetryAttributeValue] {
        let listed = Set(TelemetryAttribute.allCases.map(\.rawValue))
        var byKey: [String: String] = [:]
        for (key, value) in pairs where listed.contains(key) {
            byKey[key] = value
        }
        return byKey.keys.sorted().map { TelemetryAttributeValue(key: $0, value: byKey[$0] ?? "") }
    }
}
