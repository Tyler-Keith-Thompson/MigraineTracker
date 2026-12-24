import Clocks
import InMemoryTracing
import Metrics
import MetricsTestKit
import Telemetry
import Testing
import Tracing

// Each test binds its own tracer and metrics factory to its task (withTracer, withMetricsFactory),
// as the app's backends are bootstrapped once a process; the clock is a TestClock moved by hand, so
// each stage's duration is the step the test takes.
@Suite(.timeLimit(.minutes(1)))
struct StageTimingTests {
    enum FillError: Error {
        case transportFailed
        case rejected(String)
    }

    enum SyncProblem {
        case offline
    }

    @Test func aStageIsASpanNamedForItAndATimerOfHowLongItTook() async {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        let clock = TestClock<Duration>()
        let sut = StageTiming(subsystem: "TelemetryTests", category: "StageTimingTests", clock: AnyClock(clock))
        let expectedNanoseconds: [Int64] = [1_500_000_000]

        await withTracer(tracer) {
            await withMetricsFactory(metrics) {
                let stage = sut.begin("Working out the risk")
                await clock.advance(by: .milliseconds(1_500))
                sut.end(stage)
            }
        }

        let spans = tracer.finishedSpans
        let timers = metrics.timers(label: "stage.duration", dimensions: [("stage", "Working out the risk")])
        #expect(spans.map(\.operationName) == ["Working out the risk"])
        #expect(spans.first?.attributes.get("stage") == .string("Working out the risk"))
        #expect(timers.count == 1)
        #expect(timers.first?.values == expectedNanoseconds)
        #expect(timers.first?.dimensions.map(\.0) == ["stage"])
    }

    @Test func aMeasuredStageThatFinishesSaysSoAndItsInnerStagesAreItsChildren() async throws {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        let sut = StageTiming(subsystem: "TelemetryTests", category: "StageTimingTests", clock: AnyClock(TestClock<Duration>()))

        let actual = try await withTracer(tracer) {
            try await withMetricsFactory(metrics) {
                try await sut.measure("Filling the weather") {
                    try await sut.measure("Requesting the weather") { 24 }
                }
            }
        }

        let spans = tracer.finishedSpans
        let outer = try #require(spans.first { $0.operationName == "Filling the weather" })
        let inner = try #require(spans.first { $0.operationName == "Requesting the weather" })
        #expect(actual == 24)
        #expect(outer.attributes.get("outcome") == .string("success"))
        #expect(inner.attributes.get("outcome") == .string("success"))
        #expect(inner.traceID == outer.traceID)
        #expect(inner.parentSpanID == outer.spanID)
        #expect(outer.parentSpanID == nil)
        #expect(metrics.counters(label: "stage.failures").isEmpty)
        #expect(metrics.timers(label: "stage.duration").count == 2)
    }

    @Test func aMeasuredStageThatFailsSaysSoWithItsErrorsCaseAndCountsTheFailure() async throws {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        let sut = StageTiming(subsystem: "TelemetryTests", category: "StageTimingTests", clock: AnyClock(TestClock<Duration>()))

        await #expect(throws: FillError.self) {
            try await withTracer(tracer) {
                try await withMetricsFactory(metrics) {
                    try await sut.measure("Requesting the weather") { () throws -> Int in throw FillError.rejected("37.33, -122.03") }
                }
            }
        }

        let span = try #require(tracer.finishedSpans.first)
        let failures = metrics.counters(
            label: "stage.failures",
            dimensions: [("stage", "Requesting the weather"), ("error.case", "FillError.rejected")]
        )
        #expect(span.attributes.get("outcome") == .string("failure"))
        #expect(span.attributes.get("error.case") == .string("FillError.rejected"))
        #expect(span.status?.code == .error)
        #expect(failures.map(\.totalValue) == [1])
    }

    @Test func aMeasuredStageThatIsCancelledSaysSoAndCountsNoFailure() async throws {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        let sut = StageTiming(subsystem: "TelemetryTests", category: "StageTimingTests", clock: AnyClock(TestClock<Duration>()))

        await #expect(throws: CancellationError.self) {
            try await withTracer(tracer) {
                try await withMetricsFactory(metrics) {
                    try await sut.measure("Sharing the data keys") { () throws -> Int in throw CancellationError() }
                }
            }
        }

        let span = try #require(tracer.finishedSpans.first)
        #expect(span.attributes.get("outcome") == .string("cancelled"))
        #expect(span.attributes.get("error.case") == nil)
        #expect(metrics.counters(label: "stage.failures").isEmpty)
    }

    @Test func whateverACancelledTaskThrowsCountsAsACancellation() async throws {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        let sut = StageTiming(subsystem: "TelemetryTests", category: "StageTimingTests", clock: AnyClock(TestClock<Duration>()))

        let measuring = Task {
            try await withTracer(tracer) {
                try await withMetricsFactory(metrics) {
                    try await sut.measure("Reading the forecast for History") { () throws -> Int in
                        withUnsafeCurrentTask { $0?.cancel() }
                        throw FillError.transportFailed
                    }
                }
            }
        }
        let result = await measuring.result

        let span = try #require(tracer.finishedSpans.first)
        #expect(throws: FillError.self) { try result.get() }
        #expect(span.attributes.get("outcome") == .string("cancelled"))
        #expect(metrics.counters(label: "stage.failures").isEmpty)
    }

    @Test func aFailureTheStageGoesOnPastIsCountedByItsReasonsCase() async {
        let metrics = TestMetrics()
        let sut = StageTiming(subsystem: "TelemetryTests", category: "StageTimingTests", clock: AnyClock(TestClock<Duration>()))

        withMetricsFactory(metrics) {
            sut.countFailure(of: "Requesting the air quality", FillError.transportFailed)
            sut.countFailure(of: "Requesting the air quality", FillError.transportFailed)
            sut.countFailure(of: "Syncing with the other devices", SyncProblem.offline)
            sut.countFailure(of: "Syncing with the other devices", CancellationError())
        }

        let air = metrics.counters(
            label: "stage.failures",
            dimensions: [("stage", "Requesting the air quality"), ("error.case", "FillError.transportFailed")]
        )
        let sync = metrics.counters(
            label: "stage.failures",
            dimensions: [("stage", "Syncing with the other devices"), ("error.case", "SyncProblem.offline")]
        )
        #expect(air.map(\.totalValue) == [2])
        #expect(sync.map(\.totalValue) == [1])
        #expect(metrics.counters(label: "stage.failures").count == 2)
    }

    @Test func aFailureCountedInACancelledTaskIsntCounted() async {
        let metrics = TestMetrics()
        let sut = StageTiming(subsystem: "TelemetryTests", category: "StageTimingTests", clock: AnyClock(TestClock<Duration>()))

        let counting = Task {
            withMetricsFactory(metrics) {
                withUnsafeCurrentTask { $0?.cancel() }
                sut.countFailure(of: "Requesting the air quality", FillError.transportFailed)
            }
        }
        await counting.value

        #expect(metrics.counters(label: "stage.failures").isEmpty)
    }

    @Test func everyAttributeAndDimensionAStageRecordsIsAListedKey() async {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        let sut = StageTiming(subsystem: "TelemetryTests", category: "StageTimingTests", clock: AnyClock(TestClock<Duration>()))
        let listed = Set(TelemetryAttribute.allCases.map(\.rawValue))

        await withTracer(tracer) {
            await withMetricsFactory(metrics) {
                _ = try? await sut.measure("Working out the insights") { try await sut.measure("Analysing every kind and hunch") { 1 } }
                _ = try? await sut.measure("Requesting the weather") { () throws -> Int in throw FillError.rejected("Migraine at home") }
                sut.countFailure(of: "Syncing with the other devices", SyncProblem.offline)
            }
        }

        var keys: Set<String> = []
        for span in tracer.finishedSpans {
            span.attributes.forEach { key, _ in keys.insert(key) }
        }
        for counter in metrics.counters {
            keys.formUnion(counter.dimensions.map(\.0))
        }
        for timer in metrics.timers {
            keys.formUnion(timer.dimensions.map(\.0))
        }
        #expect(!keys.isEmpty)
        #expect(keys.isSubset(of: listed))
    }
}
