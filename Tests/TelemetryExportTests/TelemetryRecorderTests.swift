import Telemetry
@testable import TelemetryExport
import Testing

@Suite
struct TelemetryRecorderTests {
    static func span(_ name: String) -> RecordedSpan {
        RecordedSpan(
            name: name,
            traceID: Array(repeating: 1, count: 16),
            spanID: Array(repeating: 2, count: 8),
            parentSpanID: nil,
            start: 10,
            end: 20,
            attributes: [],
            status: .unset
        )
    }

    static let stage = [TelemetryAttributeValue(key: "stage", value: "Working out the risk")]

    @Test func untilItStartsNothingIsKept() {
        let sut = TelemetryRecorder()

        sut.record(Self.span("Working out the risk"))
        sut.increment("stage.failures", attributes: Self.stage, by: 1)
        sut.record("stage.duration", attributes: Self.stage, nanoseconds: 5)
        sut.keep(spans: [Self.span("Kept")])
        sut.keep(points: [MetricPoint(label: "stage.failures", attributes: [], start: 0, end: 1, value: .count(1))])
        sut.start(at: 100)
        let actual = sut.drain(at: 200)

        #expect(actual == TelemetryBatch(spans: [], points: []))
    }

    @Test func aDrainTakesTheSpansAndEachMetricsAggregateOverTheSpanOfTimeSinceTheLast() {
        let sut = TelemetryRecorder()
        let expectedPoints = [
            MetricPoint(label: "stage.duration", attributes: Self.stage, start: 100, end: 200, value: .durations(count: 3, sum: 12, min: 2, max: 7)),
            MetricPoint(label: "stage.failures", attributes: Self.stage, start: 100, end: 200, value: .count(5))
        ]

        sut.start(at: 100)
        sut.record(Self.span("First"))
        sut.record(Self.span("Second"))
        sut.increment("stage.failures", attributes: Self.stage, by: 2)
        sut.increment("stage.failures", attributes: Self.stage, by: 3)
        for nanoseconds: Int64 in [3, 7, 2] {
            sut.record("stage.duration", attributes: Self.stage, nanoseconds: nanoseconds)
        }
        let actual = sut.drain(at: 200)
        let next = sut.drain(at: 300)

        #expect(actual.spans.map(\.name) == ["First", "Second"])
        #expect(actual.points == expectedPoints)
        #expect(next == TelemetryBatch(spans: [], points: []))
    }

    @Test func theNextSpanOfTimeBeginsAtTheDrain() {
        let sut = TelemetryRecorder()
        let expected = [MetricPoint(label: "stage.failures", attributes: [], start: 200, end: 260, value: .count(1))]

        sut.start(at: 100)
        _ = sut.drain(at: 200)
        sut.increment("stage.failures", attributes: [], by: 1)
        let actual = sut.drain(at: 260)

        #expect(actual.points == expected)
    }

    @Test func startingAgainWhileRecordingKeepsTheSpanOfTimeAndWhatIsHeld() {
        let sut = TelemetryRecorder()
        let expected = [MetricPoint(label: "stage.failures", attributes: [], start: 100, end: 300, value: .count(1))]

        sut.start(at: 100)
        sut.increment("stage.failures", attributes: [], by: 1)
        sut.start(at: 200)
        let actual = sut.drain(at: 300)

        #expect(actual.points == expected)
    }

    @Test func stoppingDropsEverythingHeldAndKeepsNothingAfter() {
        let sut = TelemetryRecorder()

        sut.start(at: 100)
        sut.record(Self.span("Before"))
        sut.increment("stage.failures", attributes: [], by: 1)
        sut.keep(points: [MetricPoint(label: "stage.failures", attributes: [], start: 0, end: 1, value: .count(1))])
        sut.stop()
        sut.record(Self.span("While off"))
        let isRecording = sut.isRecording
        sut.start(at: 500)
        let actual = sut.drain(at: 600)

        #expect(isRecording == false)
        #expect(actual == TelemetryBatch(spans: [], points: []))
    }

    @Test func atMostTheNewestThousandSpansAreHeld() {
        let sut = TelemetryRecorder()

        sut.start(at: 0)
        for index in 0 ..< 1_001 {
            sut.record(Self.span("\(index)"))
        }
        let actual = sut.drain(at: 1)

        #expect(actual.spans.count == 1_000)
        #expect(actual.spans.first?.name == "1")
        #expect(actual.spans.last?.name == "1000")
    }

    @Test func whatFailedToGoComesFirstInTheNextDrainHeldToAThousand() {
        let sut = TelemetryRecorder()
        let failed = (0 ..< 999).map { Self.span("Failed \($0)") }
        let failedPoint = MetricPoint(label: "stage.failures", attributes: [], start: 0, end: 100, value: .count(4))
        let expectedPoints = [failedPoint, MetricPoint(label: "stage.failures", attributes: [], start: 100, end: 200, value: .count(1))]

        sut.start(at: 0)
        _ = sut.drain(at: 100)
        sut.record(Self.span("New 1"))
        sut.record(Self.span("New 2"))
        sut.keep(spans: failed)
        sut.keep(points: [failedPoint])
        sut.increment("stage.failures", attributes: [], by: 1)
        let actual = sut.drain(at: 200)

        #expect(actual.spans.count == 1_000)
        #expect(actual.spans.first?.name == "Failed 1")
        #expect(actual.spans.last?.name == "New 2")
        #expect(actual.points == expectedPoints)
    }

    @Test func aDrainsPointsComeInOneOrderByLabelThenAttributes() {
        let sut = TelemetryRecorder()
        let stages = ["Reading the log for the risk", "Assessing the risk", "Fitting the model"]
        let expected = ["Assessing the risk", "Fitting the model", "Reading the log for the risk"]

        sut.start(at: 0)
        for stage in stages {
            sut.increment("stage.failures", attributes: [TelemetryAttributeValue(key: "stage", value: stage)], by: 1)
        }
        let actual = sut.drain(at: 1).points.map { $0.attributes.first?.value ?? "" }

        #expect(actual == expected)
    }

    @Test func aCountOrASumPastTheLargestStaysAtTheLargest() {
        let sut = TelemetryRecorder()
        let expected = [
            MetricPoint(label: "stage.duration", attributes: [], start: 0, end: 1, value: .durations(count: 2, sum: .max, min: .max, max: .max)),
            MetricPoint(label: "stage.failures", attributes: [], start: 0, end: 1, value: .count(.max))
        ]

        sut.start(at: 0)
        sut.increment("stage.failures", attributes: [], by: .max)
        sut.increment("stage.failures", attributes: [], by: 1)
        sut.record("stage.duration", attributes: [], nanoseconds: .max)
        sut.record("stage.duration", attributes: [], nanoseconds: .max)
        let actual = sut.drain(at: 1)

        #expect(actual.points == expected)
    }
}
