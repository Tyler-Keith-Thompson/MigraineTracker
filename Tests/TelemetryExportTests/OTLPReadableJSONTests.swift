import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Telemetry
@testable import TelemetryExport
import Testing

// The values the record keeps of each export, read back as JSON, against the protobuf body the
// encoder writes from the same spans and points, read with the naive reader (ProtobufFields).
// 1_797_465_600_000_000_000 ns is 2026-12-17T00:00Z.
@Suite
struct OTLPReadableJSONTests {
    static let resource = TelemetryResource(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")

    @Test func aTracesExportReadsAsTheResourceTheScopeAndEachSpansValues() throws {
        let child = RecordedSpan(
            name: "Requesting the weather",
            traceID: Array(1 ... 16),
            spanID: Array(17 ... 24),
            parentSpanID: Array(25 ... 32),
            start: 1_797_465_600_000_000_001,
            end: 1_797_465_600_250_000_000,
            attributes: [
                TelemetryAttributeValue(key: "error.case", value: "WeatherHistoryError.rejected"),
                TelemetryAttributeValue(key: "outcome", value: "failure")
            ],
            status: .error
        )
        let root = RecordedSpan(
            name: "Filling the weather",
            traceID: Array(1 ... 16),
            spanID: Array(25 ... 32),
            parentSpanID: nil,
            start: 1_797_465_599_900_000_000,
            end: 1_797_465_600_300_000_000,
            attributes: [],
            status: .ok
        )
        let expected: NSDictionary = [
            "resource": ["service.name": "Headfront", "app.version": "1.0 (42)", "os.version": "iOS 26.2", "device.family": "iPhone"],
            "scope": "Headfront",
            "spans": [
                [
                    "name": "Requesting the weather",
                    "traceId": "0102030405060708090a0b0c0d0e0f10",
                    "spanId": "1112131415161718",
                    "parentSpanId": "191a1b1c1d1e1f20",
                    "kind": "internal",
                    "start": "2026-12-17T00:00:00.000000001Z",
                    "end": "2026-12-17T00:00:00.250000000Z",
                    "status": "error",
                    "attributes": ["error.case": "WeatherHistoryError.rejected", "outcome": "failure"]
                ],
                [
                    "name": "Filling the weather",
                    "traceId": "0102030405060708090a0b0c0d0e0f10",
                    "spanId": "191a1b1c1d1e1f20",
                    "kind": "internal",
                    "start": "2026-12-16T23:59:59.900000000Z",
                    "end": "2026-12-17T00:00:00.300000000Z",
                    "status": "ok",
                    "attributes": [String: String]()
                ]
            ]
        ]

        let actual = try JSONSerialization.jsonObject(with: OTLPReadableJSON.traces([child, root], resource: Self.resource)) as? NSDictionary

        #expect(actual == expected)
    }

    @Test func aMetricsExportReadsAsEachMetricsKindUnitAndPointsInMilliseconds() throws {
        let points = [
            MetricPoint(
                label: "stage.failures",
                attributes: [TelemetryAttributeValue(key: "stage", value: "Syncing with the other devices")],
                start: 1_797_465_600_000_000_000,
                end: 1_797_465_660_000_000_000,
                value: .count(3)
            ),
            MetricPoint(
                label: "stage.duration",
                attributes: [TelemetryAttributeValue(key: "stage", value: "Working out the risk")],
                start: 1_797_465_600_000_000_000,
                end: 1_797_465_660_000_000_000,
                value: .durations(count: 2, sum: 3_000_000, min: 500_000, max: 2_500_000)
            )
        ]
        let expected: NSDictionary = [
            "resource": ["service.name": "Headfront", "app.version": "1.0 (42)", "os.version": "iOS 26.2", "device.family": "iPhone"],
            "scope": "Headfront",
            "metrics": [
                [
                    "name": "stage.failures",
                    "kind": "counter",
                    "unit": "1",
                    "points": [[
                        "start": "2026-12-17T00:00:00.000000000Z",
                        "end": "2026-12-17T00:01:00.000000000Z",
                        "value": 3,
                        "dimensions": ["stage": "Syncing with the other devices"]
                    ]]
                ],
                [
                    "name": "stage.duration",
                    "kind": "timer",
                    "unit": "ms",
                    "points": [[
                        "start": "2026-12-17T00:00:00.000000000Z",
                        "end": "2026-12-17T00:01:00.000000000Z",
                        "count": 2,
                        "sum": 3,
                        "min": 0.5,
                        "max": 2.5,
                        "dimensions": ["stage": "Working out the risk"]
                    ]]
                ]
            ]
        ]

        let actual = try JSONSerialization.jsonObject(with: OTLPReadableJSON.metrics(points, resource: Self.resource)) as? NSDictionary

        #expect(actual == expected)
    }

    @Test func noSpansOrPointsReadAsAnEmptyList() throws {
        let traces = try JSONSerialization.jsonObject(with: OTLPReadableJSON.traces([], resource: Self.resource)) as? [String: Any]
        let metrics = try JSONSerialization.jsonObject(with: OTLPReadableJSON.metrics([], resource: Self.resource)) as? [String: Any]

        #expect((traces?["spans"] as? [Any])?.isEmpty == true)
        #expect((metrics?["metrics"] as? [Any])?.isEmpty == true)
    }

    // propertyCheck supplies only the seed; every span and point is drawn from a SwiftPRNG generator
    // through its platform-stable draws, so a failure replays from the seed in its message. The
    // reference reads the protobuf body back and writes each value as the test expects to see it.
    @Test("Whatever spans are sent, the record's values are the body's", .tags(.randomized))
    func whateverSpansAreSentTheRecordsValuesAreTheBodys() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let keys = TelemetryAttribute.allCases.map(\.rawValue)
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let spans = (0 ..< generator.integer(in: 0 ... 8)).map { index in
                RecordedSpan(
                    name: "Stage \(index)",
                    traceID: (0 ..< 16).map { _ in UInt8(generator.integer(in: 0 ... 255)) },
                    spanID: (0 ..< 8).map { _ in UInt8(generator.integer(in: 0 ... 255)) },
                    parentSpanID: generator.bernoulli(0.5) ? (0 ..< 8).map { _ in UInt8(generator.integer(in: 0 ... 255)) } : nil,
                    start: UInt64(generator.integer(in: 0 ... 4_000_000_000_000_000_000)),
                    end: UInt64(generator.integer(in: 0 ... 4_000_000_000_000_000_000)),
                    attributes: keys.filter { _ in generator.bernoulli(0.5) }.map { TelemetryAttributeValue(key: $0, value: "v\(index)") },
                    status: [RecordedSpan.Status.unset, .ok, .error][generator.integer(in: 0 ... 2)]
                )
            }
            do {
                let body = try ProtobufFields(OTLPEncoding.traces(spans, resource: Self.resource)).message(1)
                let expected = try Self.readableTraces(body)

                let actual = try JSONSerialization.jsonObject(with: OTLPReadableJSON.traces(spans, resource: Self.resource)) as? NSDictionary

                #expect(actual == expected, "seed \(seed)")
            } catch {
                Issue.record("seed \(seed): \(error)")
            }
        }
    }

    @Test("Whatever points are sent, the record's values are the body's", .tags(.randomized))
    func whateverPointsAreSentTheRecordsValuesAreTheBodys() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let keys = TelemetryAttribute.allCases.map(\.rawValue)
        let labels = ["stage.duration", "stage.failures", "other"]
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let points = (0 ..< generator.integer(in: 0 ... 8)).map { index in
                let value: MetricPoint.Value = generator.bernoulli(0.5)
                    ? .count(Int64(generator.integer(in: 0 ... 1_000_000)))
                    : .durations(
                        count: UInt64(generator.integer(in: 1 ... 1_000)),
                        sum: Int64(generator.integer(in: 0 ... 9_000_000_000)),
                        min: Int64(generator.integer(in: 0 ... 9_000_000)),
                        max: Int64(generator.integer(in: 0 ... 9_000_000_000))
                    )
                return MetricPoint(
                    label: labels[generator.integer(in: 0 ... labels.count - 1)],
                    attributes: keys.filter { _ in generator.bernoulli(0.5) }.map { TelemetryAttributeValue(key: $0, value: "v\(index)") },
                    start: UInt64(generator.integer(in: 0 ... 4_000_000_000_000_000_000)),
                    end: UInt64(generator.integer(in: 0 ... 4_000_000_000_000_000_000)),
                    value: value
                )
            }
            do {
                let body = try ProtobufFields(OTLPEncoding.metrics(points, resource: Self.resource)).message(1)
                let expected = try Self.readableMetrics(body)

                let actual = try JSONSerialization.jsonObject(with: OTLPReadableJSON.metrics(points, resource: Self.resource)) as? NSDictionary

                #expect(actual == expected, "seed \(seed)")
            } catch {
                Issue.record("seed \(seed): \(error)")
            }
        }
    }

    // MARK: The reference, read from the body

    /// The values a `ResourceSpans` holds, as the record is expected to write them.
    static func readableTraces(_ resourceSpans: ProtobufFields) throws -> NSDictionary {
        let scopeSpans = try resourceSpans.message(2)
        let spans: [NSDictionary] = try scopeSpans.messages(2).map { span in
            let statuses: [UInt64: String] = [0: "unset", 1: "ok", 2: "error"]
            let readable: NSMutableDictionary = [
                "name": try span.string(5),
                "traceId": hexadecimal(span.bytes(1) ?? []),
                "spanId": hexadecimal(span.bytes(2) ?? []),
                "kind": span.varint(6) == 1 ? "internal" : "other",
                "start": time(span.fixed64(7) ?? 0),
                "end": time(span.fixed64(8) ?? 0),
                "status": statuses[try span.message(15).varint(3) ?? 0] ?? "",
                "attributes": try span.attributes(9)
            ]
            if let parent = span.bytes(4) {
                readable["parentSpanId"] = hexadecimal(parent)
            }
            return readable
        }
        return [
            "resource": try resourceSpans.message(1).attributes(1),
            "scope": try scopeSpans.message(1).string(1),
            "spans": spans
        ]
    }

    /// The values a `ResourceMetrics` holds, as the record is expected to write them.
    static func readableMetrics(_ resourceMetrics: ProtobufFields) throws -> NSDictionary {
        let scopeMetrics = try resourceMetrics.message(2)
        let metrics: [NSDictionary] = try scopeMetrics.messages(2).map { metric in
            let isTimer = !metric.all(9).isEmpty
            let points: [NSDictionary] = try isTimer
                ? metric.message(9).messages(1).map { point in
                    [
                        "start": time(point.fixed64(2) ?? 0),
                        "end": time(point.fixed64(3) ?? 0),
                        "count": point.fixed64(4) ?? 0,
                        "sum": point.double(5) ?? 0,
                        "min": point.double(11) ?? 0,
                        "max": point.double(12) ?? 0,
                        "dimensions": try point.attributes(9)
                    ]
                }
                : metric.message(7).messages(1).map { point in
                    [
                        "start": time(point.fixed64(2) ?? 0),
                        "end": time(point.fixed64(3) ?? 0),
                        "value": Int64(bitPattern: point.fixed64(6) ?? 0),
                        "dimensions": try point.attributes(7)
                    ]
                }
            return [
                "name": try metric.string(1),
                "kind": isTimer ? "timer" : "counter",
                "unit": try metric.string(3),
                "points": points
            ]
        }
        return [
            "resource": try resourceMetrics.message(1).attributes(1),
            "scope": try scopeMetrics.message(1).string(1),
            "metrics": metrics
        ]
    }

    static func hexadecimal(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func time(_ nanoseconds: UInt64) -> String {
        let formatter = ISO8601DateFormatter()
        let whole = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(nanoseconds / 1_000_000_000)))
        return whole.replacingOccurrences(of: "Z", with: String(format: ".%09lluZ", nanoseconds % 1_000_000_000))
    }
}
