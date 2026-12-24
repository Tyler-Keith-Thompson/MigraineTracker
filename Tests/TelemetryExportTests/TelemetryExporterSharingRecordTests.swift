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

// The real exporter, recorder and record of what was shared (in memory), with the consent, the
// service and the clock mocked. Each test moves the clock 10 seconds at a time, each once the
// exporter is waiting on it again, which is also once any send and its record have ended.
@Suite(.timeLimit(.minutes(1)))
struct TelemetryExporterSharingRecordTests {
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

    @Test func eachExportAxiomTookIsRecordedOnceAsPerformanceDataAndOneThatFailedIsNot() async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(true)
            // The first minute's traces fail; everything after goes.
            let attempts = Mutex(0)
            let service = MockAxiomOTLPService()
            given(service).export(.any, signal: .any, to: .any).willProduce { _, _, _ in
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                return DeferredTask {
                    guard attempt > 1 else { throw URLError(.notConnectedToInternet) }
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
            let record = Container.sharingRecordStore()
            let sut = Container.telemetryExporter()
            let stage = [TelemetryAttributeValue(key: "stage", value: "Sharing the data keys")]
            let expectedSpans: [[String]] = [["First minute", "Second minute"]]
            let expectedMetrics = 2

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

            let actual = try await record.items().execute()
            let objects = try actual.map { try #require(try JSONSerialization.jsonObject(with: $0.json) as? [String: Any]) }
            let spans = objects.compactMap { $0["spans"] as? [[String: Any]] }.map { $0.compactMap { $0["name"] as? String } }
            #expect(actual.count == 3)
            #expect(actual.allSatisfy { $0.destination == .axiom && $0.kind == .performanceData })
            #expect(Set(actual.map(\.id)).count == 3)
            #expect(spans == expectedSpans)
            #expect(objects.filter { $0["metrics"] != nil }.count == expectedMetrics)
        }
    }

    @Test func anExportThatWasNeverSentIsNotRecorded() async throws {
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
            let record = Container.sharingRecordStore()
            let sut = Container.telemetryExporter()

            let running = Task { await sut.run(Self.configuration) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            recorder.record(Self.span("Filling the weather"))
            for _ in 0 ..< 6 {
                await clock.advance(by: .seconds(10))
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            }
            running.cancel()
            await running.value

            let actual = try await record.items().execute()
            #expect(actual.isEmpty)
        }
    }

    @Test func anExportAxiomRefusedIsNotRecorded() async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(true)
            let service = MockAxiomOTLPService()
            given(service).export(.any, signal: .any, to: .any).willProduce { _, _, _ in
                DeferredTask { throw URLError(.badServerResponse) }
            }
            let clock = TestClock<Duration>()
            Container.analyticsClient.register { analytics }
            Container.axiomOTLPService.register { service }
            Container.telemetryExportClock.register { AnyClock(clock) }
            Container.telemetryRecorder.useProduction()
            Container.telemetryExporter.useProduction()
            Container.sharingRecordStore.useProduction()
            let recorder = Container.telemetryRecorder()
            let record = Container.sharingRecordStore()
            let sut = Container.telemetryExporter()

            let running = Task { await sut.run(Self.configuration) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            recorder.record(Self.span("Filling the weather"))
            recorder.increment(StageMetric.failures, attributes: [], by: 1)
            for _ in 0 ..< 6 {
                await clock.advance(by: .seconds(10))
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            }
            running.cancel()
            await running.value

            let actual = try await record.items().execute()
            verify(service).export(.any, signal: .any, to: .any).called(2)
            #expect(actual.isEmpty)
        }
    }
}
