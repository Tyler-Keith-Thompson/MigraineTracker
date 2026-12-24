import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import Mockable
import SharingRecord
import Synchronization
import Telemetry
@testable import TelemetryExport
import Testing
import UsageAnalytics

// The real exporter and recorder, with the consent, the service and the clock mocked. The exporter
// asks for consent every 10 seconds on one timer and sends every sixth time, so each test moves the
// clock 10 seconds at a time, each once the exporter is waiting on it again, which is also once any
// send it began has ended.
@Suite(.timeLimit(.minutes(1)))
struct TelemetryExporterTests {
    static let configuration = TelemetryExportConfiguration(
        token: "xaat-0123",
        tracesDataset: "headfront-traces",
        metricsDataset: "headfront-metrics",
        resource: TelemetryResource(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
    )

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

    @Test(arguments: [String?.none, "", " \n"])
    func withoutATokenItReturnsAtOnceAndRecordsNothing(token: String?) async {
        await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(true)
            let service = MockAxiomOTLPService()
            Container.analyticsClient.register { analytics }
            Container.axiomOTLPService.register { service }
            Container.telemetryExportClock.register { AnyClock(TestClock<Duration>()) }
            Container.telemetryRecorder.useProduction()
            Container.telemetryExporter.useProduction()
            Container.sharingRecordStore.useProduction()
            var configuration = Self.configuration
            configuration.token = token
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryExporter()

            await sut.run(configuration)

            #expect(recorder.isRecording == false)
            verify(analytics).isGranted.called(.never)
            verify(service).export(.any, signal: .any, to: .any).called(.never)
        }
    }

    @Test func aDatasetAxiomDoesntTakeRecordsNothing() async {
        await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(true)
            Container.analyticsClient.register { analytics }
            Container.axiomOTLPService.register { MockAxiomOTLPService() }
            Container.telemetryExportClock.register { AnyClock(TestClock<Duration>()) }
            Container.telemetryRecorder.useProduction()
            Container.telemetryExporter.useProduction()
            Container.sharingRecordStore.useProduction()
            var configuration = Self.configuration
            configuration.metricsDataset = "headfront metrics"
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryExporter()

            await sut.run(configuration)

            #expect(recorder.isRecording == false)
        }
    }

    @Test func whileThePersonSharesWhatWasRecordedGoesOnceAMinuteSpansAndMetricsApart() async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(true)
            struct Export {
                let signal: OTLPSignal
                let body: Data
                let otlp: AxiomOTLP
            }
            let sent = Mutex<[Export]>([])
            let service = MockAxiomOTLPService()
            given(service).export(.any, signal: .any, to: .any).willProduce { body, signal, otlp in
                sent.withLock { $0.append(Export(signal: signal, body: body, otlp: otlp)) }
                return DeferredTask {}
            }
            let clock = TestClock<Duration>()
            Container.analyticsClient.register { analytics }
            Container.axiomOTLPService.register { service }
            Container.telemetryExportClock.register { AnyClock(clock) }
            Container.telemetryRecorder.useProduction()
            Container.telemetryExporter.useProduction()
            Container.sharingRecordStore.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryExporter()
            let expectedOTLP = try AxiomOTLP(token: "xaat-0123", tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")

            let running = Task { await sut.run(Self.configuration) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            recorder.record(Self.span("Filling the weather"))
            recorder.increment(StageMetric.failures, attributes: [TelemetryAttributeValue(key: "stage", value: "Filling the weather")], by: 1)
            for _ in 0 ..< 5 {
                await clock.advance(by: .seconds(10))
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            }
            let sentBeforeAMinute = sent.withLock { $0.count }
            await clock.advance(by: .seconds(10))
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            for _ in 0 ..< 6 {
                await clock.advance(by: .seconds(10))
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            }
            running.cancel()
            await running.value

            let actual = sent.withLock { $0 }
            #expect(sentBeforeAMinute == 0)
            #expect(actual.map(\.signal) == [.traces, .metrics])
            #expect(actual.allSatisfy { $0.otlp == expectedOTLP })
            let spans = try ProtobufFields(actual[0].body).message(1).message(2).messages(2)
            let metrics = try ProtobufFields(actual[1].body).message(1).message(2).messages(2)
            #expect(try spans.map { try $0.string(5) } == ["Filling the weather"])
            #expect(try metrics.map { try $0.string(1) } == ["stage.failures"])
            #expect(recorder.isRecording == false)
        }
    }

    @Test func withoutConsentNothingIsRecordedOrSent() async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            let service = MockAxiomOTLPService()
            let clock = TestClock<Duration>()
            Container.analyticsClient.register { analytics }
            Container.axiomOTLPService.register { service }
            Container.telemetryExportClock.register { AnyClock(clock) }
            Container.telemetryRecorder.useProduction()
            Container.telemetryExporter.useProduction()
            Container.sharingRecordStore.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryExporter()

            let running = Task { await sut.run(Self.configuration) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            recorder.record(Self.span("Filling the weather"))
            recorder.increment(StageMetric.failures, attributes: [], by: 1)
            let wasRecording = recorder.isRecording
            for _ in 0 ..< 6 {
                await clock.advance(by: .seconds(10))
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            }
            running.cancel()
            await running.value

            #expect(wasRecording == false)
            verify(service).export(.any, signal: .any, to: .any).called(.never)
        }
    }

    @Test func optingOutDropsWhatWasHeldSoOptingInAgainSendsNoneOfIt() async throws {
        try await withTestContainer {
            let granted = Mutex(true)
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willProduce { granted.withLock { $0 } }
            let sent = Mutex<[Data]>([])
            let service = MockAxiomOTLPService()
            given(service).export(.any, signal: .any, to: .any).willProduce { body, _, _ in
                sent.withLock { $0.append(body) }
                return DeferredTask {}
            }
            let clock = TestClock<Duration>()
            Container.analyticsClient.register { analytics }
            Container.axiomOTLPService.register { service }
            Container.telemetryExportClock.register { AnyClock(clock) }
            Container.telemetryRecorder.useProduction()
            Container.telemetryExporter.useProduction()
            Container.sharingRecordStore.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryExporter()

            let running = Task { await sut.run(Self.configuration) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            recorder.record(Self.span("Before opting out"))
            recorder.increment(StageMetric.failures, attributes: [], by: 1)
            granted.withLock { $0 = false }
            await clock.advance(by: .seconds(10))
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            let recordingAfterOptingOut = recorder.isRecording
            granted.withLock { $0 = true }
            for _ in 0 ..< 5 {
                await clock.advance(by: .seconds(10))
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            }
            running.cancel()
            await running.value

            #expect(recordingAfterOptingOut == false)
            #expect(sent.withLock { $0 }.isEmpty)
        }
    }

    @Test func whatFailedToGoIsSentAgainWithTheNextMinutes() async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(true)
            let attempts = Mutex(0)
            let sent = Mutex<[(OTLPSignal, Data)]>([])
            let service = MockAxiomOTLPService()
            given(service).export(.any, signal: .any, to: .any).willProduce { body, signal, _ in
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                return DeferredTask {
                    guard attempt > 2 else { throw URLError(.notConnectedToInternet) }
                    sent.withLock { $0.append((signal, body)) }
                }
            }
            let clock = TestClock<Duration>()
            Container.analyticsClient.register { analytics }
            Container.axiomOTLPService.register { service }
            Container.telemetryExportClock.register { AnyClock(clock) }
            Container.telemetryRecorder.useProduction()
            Container.telemetryExporter.useProduction()
            Container.sharingRecordStore.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryExporter()
            let stage = [TelemetryAttributeValue(key: "stage", value: "Sharing the data keys")]

            let running = Task { await sut.run(Self.configuration) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            recorder.record(Self.span("First minute"))
            recorder.increment(StageMetric.failures, attributes: stage, by: 1)
            for _ in 0 ..< 6 {
                await clock.advance(by: .seconds(10))
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            }
            recorder.record(Self.span("Second minute"))
            recorder.increment(StageMetric.failures, attributes: stage, by: 2)
            for _ in 0 ..< 6 {
                await clock.advance(by: .seconds(10))
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            }
            running.cancel()
            await running.value

            let actual = sent.withLock { $0 }
            #expect(actual.map(\.0) == [.traces, .metrics])
            let spans = try ProtobufFields(actual[0].1).message(1).message(2).messages(2)
            let points = try ProtobufFields(actual[1].1).message(1).message(2).message(2).message(7).messages(1)
            #expect(try spans.map { try $0.string(5) } == ["First minute", "Second minute"])
            #expect(points.map { $0.fixed64(6) } == [1, 2])
            verify(service).export(.any, signal: .any, to: .any).called(4)
        }
    }

    @Test func aQuietMinuteSendsNothing() async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(true)
            let service = MockAxiomOTLPService()
            let clock = TestClock<Duration>()
            Container.analyticsClient.register { analytics }
            Container.axiomOTLPService.register { service }
            Container.telemetryExportClock.register { AnyClock(clock) }
            Container.telemetryRecorder.useProduction()
            Container.telemetryExporter.useProduction()
            Container.sharingRecordStore.useProduction()
            let sut = Container.telemetryExporter()

            let running = Task { await sut.run(Self.configuration) }
            for _ in 0 ..< 6 {
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
                await clock.advance(by: .seconds(10))
            }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            running.cancel()
            await running.value

            verify(service).export(.any, signal: .any, to: .any).called(.never)
        }
    }
}
