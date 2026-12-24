import Foundation
import SharingRecord
import Telemetry
@testable import TelemetryExport
import Testing

// What Settings shows of an export the record kept, read from the values OTLPReadableJSON writes.
@Suite
struct SentPerformanceDataTests {
    static let resource = TelemetryResource(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
    static let everyAttribute = TelemetryAttribute.allCases.map { TelemetryAttributeValue(key: $0.rawValue, value: "value") }

    /// A traces export holding every member a span can carry: a child with its parent and every
    /// attribute, and its root.
    static var everySpanMember: SharedItem {
        let spans = [
            RecordedSpan(
                name: "Requesting the weather",
                traceID: Array(1 ... 16),
                spanID: Array(17 ... 24),
                parentSpanID: Array(25 ... 32),
                start: 1_797_465_600_000_000_000,
                end: 1_797_465_600_250_000_000,
                attributes: everyAttribute,
                status: .error
            ),
            RecordedSpan(
                name: "Filling the weather",
                traceID: Array(1 ... 16),
                spanID: Array(25 ... 32),
                parentSpanID: nil,
                start: 1_797_465_599_900_000_000,
                end: 1_797_465_600_300_000_000,
                attributes: [],
                status: .ok
            )
        ]
        return SharedItem(destination: .axiom, kind: .performanceData, sentAt: Date(), json: OTLPReadableJSON.traces(spans, resource: resource))
    }

    /// A metrics export holding every member a point can carry: a counter's and a timer's, each with
    /// every dimension.
    static var everyMetricMember: SharedItem {
        let points = [
            MetricPoint(label: StageMetric.failures, attributes: everyAttribute, start: 0, end: 60_000_000_000, value: .count(3)),
            MetricPoint(
                label: StageMetric.duration,
                attributes: everyAttribute,
                start: 0,
                end: 60_000_000_000,
                value: .durations(count: 2, sum: 3_000_000, min: 500_000, max: 2_500_000)
            )
        ]
        return SharedItem(destination: .axiom, kind: .performanceData, sentAt: Date(), json: OTLPReadableJSON.metrics(points, resource: resource))
    }

    @Test func everyValueOfATracesOrMetricsExportHasItsWords() {
        let fields = SentPerformanceData(Self.everySpanMember).fields + SentPerformanceData(Self.everyMetricMember).fields

        let unexplained = fields.filter { $0.meaning == SentPerformanceData.unexplained }.map(\.name)

        #expect(!fields.isEmpty)
        #expect(unexplained == [])
    }

    // The other way round: words for a member no export writes would explain nothing sent.
    @Test func everyMeaningNamesAValueAnExportWrites() {
        let written = Set(
            (SentPerformanceData(Self.everySpanMember).fields + SentPerformanceData(Self.everyMetricMember).fields).map { field in
                field.name.replacingOccurrences(of: #"\[\d+\]"#, with: "[]", options: .regularExpression)
            }
        )

        let unwritten = SentPerformanceData.memberMeanings.map(\.name).filter { !written.contains($0) }

        #expect(unwritten == [])
    }

    @Test func aTracesExportListsTheResourceThenEachSpansValuesByPathInTheOrderOfTheirWords() {
        let expectedFirst = [
            "resource.service.name", "resource.app.version", "resource.os.version", "resource.device.family", "scope",
            "spans[1].name", "spans[1].traceId", "spans[1].spanId", "spans[1].parentSpanId", "spans[1].kind",
            "spans[1].start", "spans[1].end", "spans[1].status", "spans[1].attributes.stage"
        ]
        let expectedName = "How long 2 pieces of Headfront's work took"

        let actual = SentPerformanceData(Self.everySpanMember)

        #expect(Array(actual.fields.map(\.name).prefix(expectedFirst.count)) == expectedFirst)
        #expect(actual.fields.first { $0.name == "spans[2].name" }?.value == "Filling the weather")
        #expect(actual.fields.first { $0.name == "spans[1].start" }?.value == "2026-12-17T00:00:00.000000000Z")
        #expect(actual.plainName == expectedName)
    }

    @Test func aMetricsExportListsEachPointsValues() {
        let expectedName = "How often and how long Headfront's work ran"

        let actual = SentPerformanceData(Self.everyMetricMember)

        #expect(actual.plainName == expectedName)
        #expect(actual.fields.first { $0.name == "metrics[1].points[1].value" }?.value == "3")
        #expect(actual.fields.first { $0.name == "metrics[2].points[1].sum" }?.value == "3")
        #expect(actual.fields.first { $0.name == "metrics[2].points[1].min" }?.value == "0.5")
        #expect(actual.fields.first { $0.name == "metrics[2].kind" }?.value == "timer")
    }

    @Test func oneSpanIsOnePiece() {
        let span = RecordedSpan(name: "Stage", traceID: [1], spanID: [2], parentSpanID: nil, start: 0, end: 1, attributes: [], status: .ok)
        let json = OTLPReadableJSON.traces([span], resource: Self.resource)
        let item = SharedItem(destination: .axiom, kind: .performanceData, sentAt: Date(), json: json)
        let expected = "How long 1 piece of Headfront's work took"

        let actual = SentPerformanceData(item).plainName

        #expect(actual == expected)
    }

    @Test func anItemThatIsntAnObjectReadsAsPerformanceDataWithNoFields() {
        let item = SharedItem(destination: .axiom, kind: .performanceData, sentAt: Date(), json: Data("[1]".utf8))

        let actual = SentPerformanceData(item)

        #expect(actual.plainName == "Performance data")
        #expect(actual.fields.isEmpty)
    }

    @Test func aMemberWithoutWordsSaysSo() {
        let item = SharedItem(destination: .axiom, kind: .performanceData, sentAt: Date(), json: Data(#"{"spans":[],"later":1}"#.utf8))
        let expected = [SharedField(name: "later", value: "1", meaning: "Headfront has no words for this yet.")]

        let actual = SentPerformanceData(item).fields

        #expect(actual == expected)
    }
}
