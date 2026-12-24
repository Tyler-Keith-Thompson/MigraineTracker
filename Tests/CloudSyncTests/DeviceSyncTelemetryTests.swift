import Afluent
import CloudSync
import DependencyInjection
import EnvelopeEncryption
import Foundation
import InMemoryTracing
import Metrics
import MetricsTestKit
import MigraineLog
import Mockable
import PressureHistory
import Testing
import Tracing

// The real sync over mocked stores, a mocked data key store and a mocked iCloud zone, traced and
// timed into a tracer and metrics factory bound to the test's task, where the sync is made, as its
// passes run in a queue made with it.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncTelemetryTests {
    @Test func aPassIsASpanAndATimerAndAPassThatEndsNotSyncingCountsItsProblem() async throws {
        let dataKey = DataKey()
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { throw RecordSyncError.networkFailure }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        let expected = SyncStatus.notSyncing(.offline)

        let actual = try await withTracer(tracer) {
            try await withMetricsFactory(metrics) {
                try await withTestContainer {
                    Container.recordSync.register { sync }
                    Container.dataKeyStore.register { dataKeys }
                    Container.pressureHistoryStore.register { history }
                    Container.migraineLogStore.register { log }
                    Container.hunchStore.useProduction()
                    Container.syncStateStore.useProduction()
                    Container.deviceSync.useProduction()
                    return try await Container.deviceSync().run().execute()
                }
            }
        }

        let span = try #require(tracer.finishedSpans.first)
        let timers = metrics.timers(label: "stage.duration", dimensions: [("stage", "Syncing with the other devices")])
        let failures = metrics.counters(
            label: "stage.failures",
            dimensions: [("stage", "Syncing with the other devices"), ("error.case", "SyncProblem.offline")]
        )
        #expect(actual == expected)
        #expect(tracer.finishedSpans.map(\.operationName) == ["Syncing with the other devices"])
        #expect(span.attributes.get("outcome") == .string("success"))
        #expect(timers.count == 1)
        #expect(failures.map(\.totalValue) == [1])
    }
}
