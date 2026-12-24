import Foundation

// The record of what was shared holds JSON, and the export requests go as protobuf, which would
// show as base64. So the record keeps this: the values ``OTLPEncoding`` writes, from the same spans,
// points and resource, named as a person can read them. It isn't OTLP's own JSON encoding, which
// writes times as strings of nanoseconds and identifiers in base64; Settings says it isn't the
// bytes sent.
/// The values of an OTLP export request, written as JSON to show a person what was sent.
enum OTLPReadableJSON {
    /// The values of ``OTLPEncoding/traces(_:resource:)``'s request of `spans` under `resource`.
    ///
    /// - Returns: A JSON object: `resource`, `scope`, and `spans`, each with its `name`, `traceId`,
    ///   `spanId`, `parentSpanId` (a trace's root has none), `kind`, `start`, `end`, `status` and
    ///   `attributes`.
    static func traces(_ spans: [RecordedSpan], resource: TelemetryResource) -> Data {
        encoded(ReadableTraces(resource: resource.readable, scope: OTLPEncoding.serviceName, spans: spans.map(ReadableSpan.init)))
    }

    /// The values of ``OTLPEncoding/metrics(_:resource:)``'s request of `points` under `resource`.
    ///
    /// - Returns: A JSON object: `resource`, `scope`, and `metrics`, each with its `name`, `kind`
    ///   (counter or timer), `unit` and `points`: a counter's `value`, a timer's `count`, `sum`,
    ///   `min` and `max` in milliseconds, each with its `start`, `end` and `dimensions`.
    static func metrics(_ points: [MetricPoint], resource: TelemetryResource) -> Data {
        encoded(ReadableMetrics(resource: resource.readable, scope: OTLPEncoding.serviceName, metrics: points.metrics.map(ReadableMetric.init)))
    }

    // Every value is a string, a whole number or a finite double, so the encoder never throws and
    // the fallback never runs.
    private static func encoded(_ value: some Encodable) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)) ?? Data("{}".utf8)
    }
}

private struct ReadableTraces: Encodable {
    let resource: [String: String]
    let scope: String
    let spans: [ReadableSpan]
}

private struct ReadableSpan: Encodable {
    let name: String
    let traceId: String
    let spanId: String
    let parentSpanId: String?
    let kind = "internal"
    let start: String
    let end: String
    let status: String
    let attributes: [String: String]

    init(_ span: RecordedSpan) {
        name = span.name
        traceId = span.traceID.hexadecimal
        spanId = span.spanID.hexadecimal
        parentSpanId = span.parentSpanID?.hexadecimal
        start = span.start.readableTime
        end = span.end.readableTime
        status = switch span.status {
        case .unset: "unset"
        case .ok: "ok"
        case .error: "error"
        }
        attributes = span.attributes.readable
    }
}

private struct ReadableMetrics: Encodable {
    let resource: [String: String]
    let scope: String
    let metrics: [ReadableMetric]
}

private struct ReadableMetric: Encodable {
    let name: String
    let kind: String
    let unit: String
    let points: [ReadablePoint]

    init(_ metric: MetricGroup) {
        name = metric.label
        kind = metric.isTimer ? "timer" : "counter"
        unit = metric.isTimer ? "ms" : "1"
        points = metric.points.map(ReadablePoint.init)
    }
}

// Optionals left out when nil, so a counter's point holds `value` alone and a timer's the rest.
private struct ReadablePoint: Encodable {
    let start: String
    let end: String
    let value: Int64?
    let count: UInt64?
    let sum: Double?
    let min: Double?
    let max: Double?
    let dimensions: [String: String]

    init(_ point: MetricPoint) {
        start = point.start.readableTime
        end = point.end.readableTime
        dimensions = point.attributes.readable
        switch point.value {
        case .count(let count):
            value = count
            self.count = nil
            sum = nil
            min = nil
            max = nil
        case .durations(let count, let sum, let min, let max):
            value = nil
            self.count = count
            self.sum = Double(sum) / OTLPEncoding.nanosecondsPerMillisecond
            self.min = Double(min) / OTLPEncoding.nanosecondsPerMillisecond
            self.max = Double(max) / OTLPEncoding.nanosecondsPerMillisecond
        }
    }
}

extension TelemetryResource {
    /// The resource's attributes by key.
    fileprivate var readable: [String: String] {
        attributes.readable
    }
}

extension [TelemetryAttributeValue] {
    /// The attributes by key; each key is listed once, as ``TelemetryAttributeValue/allowed(_:)``
    /// keeps one value a key.
    fileprivate var readable: [String: String] {
        Dictionary(map { ($0.key, $0.value) }) { _, last in last }
    }
}

extension [UInt8] {
    /// The bytes in lowercase hexadecimal, two digits a byte.
    fileprivate var hexadecimal: String {
        map { byte in
            let digits = String(byte, radix: 16)
            return digits.count == 1 ? "0" + digits : digits
        }
        .joined()
    }
}

extension UInt64 {
    /// These nanoseconds since 1970 as an ISO 8601 time in UTC, to the nanosecond.
    fileprivate var readableTime: String {
        let seconds = self / 1_000_000_000
        let digits = String(self % 1_000_000_000)
        let whole = Date(timeIntervalSince1970: TimeInterval(seconds)).formatted(Date.ISO8601FormatStyle())
        return whole.dropLast() + "." + String(repeating: "0", count: 9 - digits.count) + digits + "Z"
    }
}
