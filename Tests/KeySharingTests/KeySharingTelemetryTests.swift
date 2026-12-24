import Afluent
import Clocks
import DependencyInjection
import EnvelopeEncryption
import InMemoryTracing
import KeySharing
import Metrics
import MetricsTestKit
import Mockable
import Testing
import Tracing

// The real key sharing and data key store over a mocked Keychain and a mocked iCloud zone, traced and
// timed into a tracer and metrics factory bound to the test's task, where the key sharing is made,
// as its passes run in a queue made with it. The pass's clock is a TestClock no test here advances.
@Suite(.timeLimit(.minutes(1)))
struct KeySharingTelemetryTests {
    @Test func aPassIsASpanAndATimerOfSharingTheDataKeys() async throws {
        let database = MockKeySharingDatabase()
        given(database).accountIsAvailable().willProduce { DeferredTask<Bool> { false }.eraseToAnyUnitOfWork() }
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willReturn(nil)
            .add(.any, account: .any).willReturn()
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()

        try await withTracer(tracer) {
            try await withMetricsFactory(metrics) {
                try await withTestContainer {
                    Container.envelopeEncryptionKeychain.register { keychain }
                    Container.keySharingDatabase.register { database }
                    Container.dataKeyCreationGate.register { DataKeyCreationGate(held: true) }
                    Container.dataKeyStore.useProduction()
                    Container.dataKeySharing.useProduction()
                    Container.keySharingClock.register { AnyClock(TestClock()) }
                    _ = try await Container.dataKeySharing().run().execute()
                }
            }
        }

        let span = try #require(tracer.finishedSpans.first)
        let timers = metrics.timers(label: "stage.duration", dimensions: [("stage", "Sharing the data keys")])
        #expect(tracer.finishedSpans.map(\.operationName) == ["Sharing the data keys"])
        #expect(span.attributes.get("outcome") == .string("success"))
        #expect(timers.count == 1)
        #expect(metrics.counters(label: "stage.failures").isEmpty)
    }

    @Test func aPassThatFailsCountsTheFailureByItsCase() async throws {
        let database = MockKeySharingDatabase()
        given(database).accountIsAvailable().willProduce { DeferredTask<Bool> { throw KeySharingError.networkFailure }.eraseToAnyUnitOfWork() }
        let keychain = MockKeychain()
        given(keychain).data(account: .any).willReturn(nil)
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()

        await withTracer(tracer) {
            await withMetricsFactory(metrics) {
                await withTestContainer {
                    Container.envelopeEncryptionKeychain.register { keychain }
                    Container.keySharingDatabase.register { database }
                    Container.dataKeyCreationGate.register { DataKeyCreationGate(held: true) }
                    Container.dataKeyStore.useProduction()
                    Container.dataKeySharing.useProduction()
                    Container.keySharingClock.register { AnyClock(TestClock()) }
                    _ = try? await Container.dataKeySharing().run().execute()
                }
            }
        }

        let span = try #require(tracer.finishedSpans.first)
        let failures = metrics.counters(
            label: "stage.failures",
            dimensions: [("stage", "Sharing the data keys"), ("error.case", "KeySharingError.networkFailure")]
        )
        #expect(span.attributes.get("outcome") == .string("failure"))
        #expect(span.attributes.get("error.case") == .string("KeySharingError.networkFailure"))
        #expect(failures.map(\.totalValue) == [1])
    }
}
