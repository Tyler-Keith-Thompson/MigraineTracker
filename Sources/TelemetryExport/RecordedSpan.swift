/// A span that ended while the person shared, as it is sent.
struct RecordedSpan: Equatable, Sendable {
    /// How a span ended, as OTLP's status code says it.
    enum Status: UInt64, Sendable {
        /// No status was set.
        case unset = 0
        /// The work succeeded.
        case ok = 1
        /// The work failed.
        case error = 2
    }

    /// The span's name, the stage's.
    let name: String
    /// The trace it belongs to: 16 random bytes.
    let traceID: [UInt8]
    /// The span's own identifier: 8 random bytes.
    let spanID: [UInt8]
    /// Its parent's identifier, or `nil` for a trace's root.
    let parentSpanID: [UInt8]?
    /// When it began, in nanoseconds since 1970.
    let start: UInt64
    /// When it ended, in nanoseconds since 1970.
    let end: UInt64
    /// Its attributes, already held to the listed keys.
    let attributes: [TelemetryAttributeValue]
    /// How it ended.
    let status: Status
}
