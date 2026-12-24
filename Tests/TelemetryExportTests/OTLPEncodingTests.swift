import Foundation
import Telemetry
@testable import TelemetryExport
import Testing

// Each body is read back with the naive reader (ProtobufFields) against opentelemetry-proto's field
// numbers. 1_797_465_600_000_000_000 ns is 2026-12-17T00:00Z.
@Suite
struct OTLPEncodingTests {
    static let resource = TelemetryResource(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")

    @Test func aTracesBodyIsOneResourceWithTheAppAndDeviceThenOneScopeOfEverySpan() throws {
        let child = RecordedSpan(
            name: "Requesting the weather",
            traceID: Array(1 ... 16),
            spanID: Array(17 ... 24),
            parentSpanID: Array(25 ... 32),
            start: 1_797_465_600_000_000_000,
            end: 1_797_465_600_250_000_000,
            attributes: [
                TelemetryAttributeValue(key: "error.case", value: "WeatherHistoryError.rejected"),
                TelemetryAttributeValue(key: "outcome", value: "failure"),
                TelemetryAttributeValue(key: "stage", value: "Requesting the weather")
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
            attributes: [TelemetryAttributeValue(key: "stage", value: "Filling the weather")],
            status: .unset
        )
        let expectedResource = ["service.name": "Headfront", "app.version": "1.0 (42)", "os.version": "iOS 26.2", "device.family": "iPhone"]

        let actual = try ProtobufFields(OTLPEncoding.traces([child, root], resource: Self.resource))

        let resourceSpans = try actual.message(1)
        let scopeSpans = try resourceSpans.message(2)
        let spans = try scopeSpans.messages(2)
        #expect(actual.fields.count == 1)
        #expect(try resourceSpans.message(1).attributes(1) == expectedResource)
        #expect(try resourceSpans.message(1).attributeKeys(1) == ["service.name", "app.version", "os.version", "device.family"])
        #expect(try scopeSpans.message(1).string(1) == "Headfront")
        #expect(spans.count == 2)
        #expect(spans[0].bytes(1) == Array(1 ... 16))
        #expect(spans[0].bytes(2) == Array(17 ... 24))
        #expect(spans[0].bytes(4) == Array(25 ... 32))
        #expect(try spans[0].string(5) == "Requesting the weather")
        #expect(spans[0].varint(6) == 1)
        #expect(spans[0].fixed64(7) == 1_797_465_600_000_000_000)
        #expect(spans[0].fixed64(8) == 1_797_465_600_250_000_000)
        #expect(try spans[0].attributes(9) == ["error.case": "WeatherHistoryError.rejected", "outcome": "failure", "stage": "Requesting the weather"])
        #expect(try spans[0].message(15).varint(3) == 2)
        #expect(spans[1].bytes(4) == nil)
        #expect(try spans[1].string(5) == "Filling the weather")
        #expect(try spans[1].message(15).varint(3) == 0)
    }

    @Test func aCountersPointsAreAMonotonicDeltaSumAndATimersAHistogramInMilliseconds() throws {
        let points = [
            MetricPoint(
                label: "stage.failures",
                attributes: [
                    TelemetryAttributeValue(key: "error.case", value: "SyncProblem.offline"),
                    TelemetryAttributeValue(key: "stage", value: "Syncing with the other devices")
                ],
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

        let actual = try ProtobufFields(OTLPEncoding.metrics(points, resource: Self.resource))

        let resourceMetrics = try actual.message(1)
        let scopeMetrics = try resourceMetrics.message(2)
        let metrics = try scopeMetrics.messages(2)
        let sum = try metrics[0].message(7)
        let number = try sum.message(1)
        let histogram = try metrics[1].message(9)
        let durations = try histogram.message(1)
        #expect(try resourceMetrics.message(1).attributeKeys(1) == ["service.name", "app.version", "os.version", "device.family"])
        #expect(try scopeMetrics.message(1).string(1) == "Headfront")
        #expect(metrics.count == 2)
        #expect(try metrics[0].string(1) == "stage.failures")
        #expect(try metrics[0].string(3) == "1")
        #expect(sum.varint(2) == 1)
        #expect(sum.varint(3) == 1)
        #expect(number.fixed64(2) == 1_797_465_600_000_000_000)
        #expect(number.fixed64(3) == 1_797_465_660_000_000_000)
        #expect(number.fixed64(6) == 3)
        #expect(try number.attributes(7) == ["error.case": "SyncProblem.offline", "stage": "Syncing with the other devices"])
        #expect(try metrics[1].string(1) == "stage.duration")
        #expect(try metrics[1].string(3) == "ms")
        #expect(histogram.varint(2) == 1)
        #expect(durations.fixed64(2) == 1_797_465_600_000_000_000)
        #expect(durations.fixed64(3) == 1_797_465_660_000_000_000)
        #expect(durations.fixed64(4) == 2)
        #expect(durations.double(5) == 3)
        #expect(durations.bytes(6) == [2, 0, 0, 0, 0, 0, 0, 0])
        #expect(try durations.attributes(9) == ["stage": "Working out the risk"])
        #expect(durations.double(11) == 0.5)
        #expect(durations.double(12) == 2.5)
    }

    @Test func pointsOfOneLabelAndKindShareAMetricInTheOrderOfTheFirstOfEach() throws {
        let points = ["Requesting the weather", "Filling the weather"].flatMap { stage in
            [
                MetricPoint(
                    label: "stage.duration",
                    attributes: [TelemetryAttributeValue(key: "stage", value: stage)],
                    start: 0,
                    end: 1,
                    value: .durations(count: 1, sum: 1, min: 1, max: 1)
                ),
                MetricPoint(
                    label: "stage.failures",
                    attributes: [TelemetryAttributeValue(key: "stage", value: stage)],
                    start: 0,
                    end: 1,
                    value: .count(1)
                )
            ]
        }
        let expected = ["stage.duration", "stage.failures"]

        let actual = try ProtobufFields(OTLPEncoding.metrics(points, resource: Self.resource))

        let metrics = try actual.message(1).message(2).messages(2)
        #expect(try metrics.map { try $0.string(1) } == expected)
        #expect(try metrics[0].message(9).messages(1).count == 2)
        #expect(try metrics[1].message(7).messages(1).count == 2)
    }

    @Test func aNegativeCountIsSentAsItsTwosComplement() throws {
        let points = [MetricPoint(label: "stage.failures", attributes: [], start: 0, end: 1, value: .count(-1))]

        let actual = try ProtobufFields(OTLPEncoding.metrics(points, resource: Self.resource))

        let number = try actual.message(1).message(2).message(2).message(7).message(1)
        #expect(number.fixed64(6) == UInt64.max)
    }

    @Test func noSpansOrPointsIsAResourceWithAnEmptyScope() throws {
        let traces = try ProtobufFields(OTLPEncoding.traces([], resource: Self.resource))
        let metrics = try ProtobufFields(OTLPEncoding.metrics([], resource: Self.resource))

        #expect(try traces.message(1).message(2).messages(2).isEmpty)
        #expect(try metrics.message(1).message(2).messages(2).isEmpty)
    }

    // The keys that leave the device: the resource's, pinned here, and the spans' and points', which
    // are TelemetryAttribute's alone.
    @Test func everyKeyABodyCarriesIsServiceNameOrAListedKey() throws {
        let listed = Set(TelemetryAttribute.allCases.map(\.rawValue) + ["service.name"])
        let attributes = TelemetryAttribute.allCases.map { TelemetryAttributeValue(key: $0.rawValue, value: "value") }
        let span = RecordedSpan(
            name: "Stage",
            traceID: Array(repeating: 1, count: 16),
            spanID: Array(repeating: 2, count: 8),
            parentSpanID: nil,
            start: 0,
            end: 1,
            attributes: attributes,
            status: .ok
        )
        let points = [
            MetricPoint(label: "stage.failures", attributes: attributes, start: 0, end: 1, value: .count(1)),
            MetricPoint(label: "stage.duration", attributes: attributes, start: 0, end: 1, value: .durations(count: 1, sum: 1, min: 1, max: 1))
        ]
        let expectedResourceKeys = ["service.name", "app.version", "os.version", "device.family"]

        let traces = try ProtobufFields(OTLPEncoding.traces([span], resource: Self.resource)).message(1)
        let metrics = try ProtobufFields(OTLPEncoding.metrics(points, resource: Self.resource)).message(1)

        var keys = try traces.message(1).attributeKeys(1) + metrics.message(1).attributeKeys(1)
        keys += try traces.message(2).message(2).attributeKeys(9)
        let metricMessages = try metrics.message(2).messages(2)
        keys += try metricMessages[0].message(7).message(1).attributeKeys(7)
        keys += try metricMessages[1].message(9).message(1).attributeKeys(9)
        #expect(OTLPEncoding.resourceKeys == expectedResourceKeys)
        #expect(Set(keys).isSubset(of: listed))
    }
}
