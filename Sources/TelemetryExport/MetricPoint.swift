/// A metric's aggregate over one span of time, as it is sent.
struct MetricPoint: Equatable, Sendable {
    /// What a point holds.
    enum Value: Equatable, Sendable {
        /// A counter's increase over the span.
        case count(Int64)
        /// A timer's durations over the span: how many, their sum, the shortest and the longest, in
        /// nanoseconds.
        case durations(count: UInt64, sum: Int64, min: Int64, max: Int64)
    }

    /// The metric's label, such as "stage.duration".
    let label: String
    /// Its attributes, already held to the listed keys.
    let attributes: [TelemetryAttributeValue]
    /// When the span of time began, in nanoseconds since 1970.
    let start: UInt64
    /// When it ended, in nanoseconds since 1970.
    let end: UInt64
    /// The aggregate.
    let value: Value
}
