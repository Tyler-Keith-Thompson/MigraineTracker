import CoreMetrics
import DependencyInjection
import Metrics
import Telemetry
@testable import TelemetryExport
import Testing

// The metrics factory the app bootstraps, bound to each test's task with withMetricsFactory, over
// the real recorder.
@Suite
struct TelemetryMetricsFactoryTests {
    @Test func countersAndTimersAddUpInTheRecorderUnderTheirListedDimensionsAlone() {
        withTestContainer {
            Container.telemetryRecorder.useProduction()
            Container.telemetryMetricsFactory.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryMetricsFactory()
            let stage = [TelemetryAttributeValue(key: "stage", value: "Syncing with the other devices")]
            let expected = [
                MetricPoint(label: "stage.duration", attributes: stage, start: 0, end: 1, value: .durations(count: 2, sum: 9, min: 4, max: 5)),
                MetricPoint(
                    label: "stage.failures",
                    attributes: [TelemetryAttributeValue(key: "error.case", value: "SyncProblem.offline")] + stage,
                    start: 0,
                    end: 1,
                    value: .count(3)
                )
            ]
            recorder.start(at: 0)

            withMetricsFactory(sut) {
                let counter = Counter(
                    label: "stage.failures",
                    dimensions: [("stage", "Syncing with the other devices"), ("error.case", "SyncProblem.offline"), ("kind", "migraine")]
                )
                counter.increment(by: 2)
                counter.increment()
                let timer = Metrics.Timer(label: "stage.duration", dimensions: [("stage", "Syncing with the other devices"), ("latitude", "37.33")])
                timer.recordNanoseconds(4)
                timer.recordNanoseconds(5)
            }
            let actual = recorder.drain(at: 1).points

            #expect(actual == expected)
        }
    }

    @Test func everyOtherKindOfMetricIsKeptNowhere() {
        withTestContainer {
            Container.telemetryRecorder.useProduction()
            Container.telemetryMetricsFactory.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryMetricsFactory()
            recorder.start(at: 0)

            withMetricsFactory(sut) {
                FloatingPointCounter(label: "pressure", dimensions: []).increment(by: 1013.2)
                Meter(label: "pressure", dimensions: []).set(1013.2)
                Recorder(label: "pressure", dimensions: []).record(1013.2)
            }
            let actual = recorder.drain(at: 1)

            #expect(actual.points.isEmpty)
        }
    }

    @Test func whileNotRecordingNothingIsKept() {
        withTestContainer {
            Container.telemetryRecorder.useProduction()
            Container.telemetryMetricsFactory.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryMetricsFactory()

            withMetricsFactory(sut) {
                Counter(label: "stage.failures", dimensions: []).increment()
                Metrics.Timer(label: "stage.duration", dimensions: []).recordNanoseconds(4)
            }
            recorder.start(at: 0)
            let actual = recorder.drain(at: 1)

            #expect(actual.points.isEmpty)
        }
    }
}
