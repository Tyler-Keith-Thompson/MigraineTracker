import Foundation
import Telemetry

// OTLP's protobuf messages (opentelemetry-proto, collector/trace/v1 and collector/metrics/v1), the
// fields the app sends alone, with their numbers. Protobuf rather than OTLP's JSON: Axiom takes JSON
// metrics only where the organization has turned them on, and protobuf everywhere.
/// The bodies of OTLP/HTTP's export requests.
enum OTLPEncoding {
    /// The name the app goes under in Axiom: the resource's `service.name` and the scope's name.
    static let serviceName = "Headfront"
    /// The resource's attribute keys, in the order sent: `service.name`, then those of
    /// ``Telemetry/TelemetryAttribute`` that describe the app and the device.
    static let resourceKeys = [
        "service.name",
        TelemetryAttribute.appVersion.rawValue,
        TelemetryAttribute.osVersion.rawValue,
        TelemetryAttribute.deviceFamily.rawValue
    ]
    /// Nanoseconds in a millisecond, a timer's unit as sent.
    static let nanosecondsPerMillisecond = 1e6

    /// An `ExportTraceServiceRequest` of `spans`, each an internal span, under `resource`.
    static func traces(_ spans: [RecordedSpan], resource: TelemetryResource) -> Data {
        var request = ProtobufWriter()
        request.messageField(1) { resourceSpans in
            resourceSpans.messageField(1) { $0.resource(resource) }
            resourceSpans.messageField(2) { scopeSpans in
                scopeSpans.messageField(1) { $0.stringField(1, serviceName) }
                for span in spans {
                    scopeSpans.messageField(2) { $0.span(span) }
                }
            }
        }
        return Data(request.bytes)
    }

    /// An `ExportMetricsServiceRequest` of `points` under `resource`: a counter's as a monotonic
    /// delta sum, a timer's as a delta histogram in milliseconds with a single bucket, one metric a
    /// label and kind, in the order of the first point of each.
    static func metrics(_ points: [MetricPoint], resource: TelemetryResource) -> Data {
        var request = ProtobufWriter()
        request.messageField(1) { resourceMetrics in
            resourceMetrics.messageField(1) { $0.resource(resource) }
            resourceMetrics.messageField(2) { scopeMetrics in
                scopeMetrics.messageField(1) { $0.stringField(1, serviceName) }
                for metric in points.metrics {
                    scopeMetrics.messageField(2) { $0.metric(metric) }
                }
            }
        }
        return Data(request.bytes)
    }
}

// Internal, as OTLPReadableJSON writes the same metrics the same way.
/// One metric's points, all of one kind.
struct MetricGroup {
    let label: String
    let isTimer: Bool
    var points: [MetricPoint]
}

extension [MetricPoint] {
    /// The points grouped into metrics by label and kind, in the order of each one's first point.
    var metrics: [MetricGroup] {
        var groups: [MetricGroup] = []
        for point in self {
            if let index = groups.firstIndex(where: { $0.label == point.label && $0.isTimer == point.isTimer }) {
                groups[index].points.append(point)
            } else {
                groups.append(MetricGroup(label: point.label, isTimer: point.isTimer, points: [point]))
            }
        }
        return groups
    }
}

extension MetricPoint {
    /// Whether the point is a timer's.
    var isTimer: Bool {
        if case .durations = value {
            return true
        }
        return false
    }
}

extension TelemetryResource {
    /// The resource's attributes as sent: each of ``OTLPEncoding/resourceKeys`` with its value, in
    /// that order.
    var attributes: [TelemetryAttributeValue] {
        let values = [OTLPEncoding.serviceName, appVersion, osVersion, deviceFamily]
        return zip(OTLPEncoding.resourceKeys, values).map { TelemetryAttributeValue(key: $0, value: $1) }
    }
}

extension ProtobufWriter {
    /// OTLP's `SpanKind.SPAN_KIND_INTERNAL`.
    private static let internalKind: UInt64 = 1
    /// OTLP's `AggregationTemporality.AGGREGATION_TEMPORALITY_DELTA`.
    private static let deltaTemporality: UInt64 = 1
    /// A `Resource`'s fields: its attributes.
    fileprivate mutating func resource(_ resource: TelemetryResource) {
        for attribute in resource.attributes {
            self.attribute(1, key: attribute.key, value: attribute.value)
        }
    }

    /// A `KeyValue` with a string `AnyValue`, as field `number`.
    private mutating func attribute(_ number: UInt64, key: String, value: String) {
        messageField(number) { keyValue in
            keyValue.stringField(1, key)
            keyValue.messageField(2) { $0.stringField(1, value) }
        }
    }

    /// A `Span`'s fields.
    fileprivate mutating func span(_ span: RecordedSpan) {
        bytesField(1, span.traceID)
        bytesField(2, span.spanID)
        if let parent = span.parentSpanID {
            bytesField(4, parent)
        }
        stringField(5, span.name)
        varintField(6, Self.internalKind)
        fixed64Field(7, span.start)
        fixed64Field(8, span.end)
        for attribute in span.attributes {
            self.attribute(9, key: attribute.key, value: attribute.value)
        }
        messageField(15) { $0.varintField(3, span.status.rawValue) }
    }

    /// A `Metric`'s fields.
    fileprivate mutating func metric(_ metric: MetricGroup) {
        stringField(1, metric.label)
        stringField(3, metric.isTimer ? "ms" : "1")
        if metric.isTimer {
            messageField(9) { histogram in
                for point in metric.points {
                    histogram.messageField(1) { $0.histogramPoint(point) }
                }
                histogram.varintField(2, Self.deltaTemporality)
            }
        } else {
            messageField(7) { sum in
                for point in metric.points {
                    sum.messageField(1) { $0.numberPoint(point) }
                }
                sum.varintField(2, Self.deltaTemporality)
                sum.varintField(3, 1)
            }
        }
    }

    /// A `NumberDataPoint`'s fields, for a counter's point.
    private mutating func numberPoint(_ point: MetricPoint) {
        guard case .count(let count) = point.value else { return }
        fixed64Field(2, point.start)
        fixed64Field(3, point.end)
        fixed64Field(6, UInt64(bitPattern: count))
        for attribute in point.attributes {
            self.attribute(7, key: attribute.key, value: attribute.value)
        }
    }

    /// A `HistogramDataPoint`'s fields, for a timer's point: one bucket holding every duration.
    private mutating func histogramPoint(_ point: MetricPoint) {
        guard case .durations(let count, let sum, let min, let max) = point.value else { return }
        fixed64Field(2, point.start)
        fixed64Field(3, point.end)
        fixed64Field(4, count)
        doubleField(5, Double(sum) / OTLPEncoding.nanosecondsPerMillisecond)
        packedFixed64Field(6, [count])
        for attribute in point.attributes {
            self.attribute(9, key: attribute.key, value: attribute.value)
        }
        doubleField(11, Double(min) / OTLPEncoding.nanosecondsPerMillisecond)
        doubleField(12, Double(max) / OTLPEncoding.nanosecondsPerMillisecond)
    }
}
