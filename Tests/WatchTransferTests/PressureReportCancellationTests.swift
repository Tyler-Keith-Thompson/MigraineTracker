#if canImport(Dispatch)
import Afluent
import AfluentTesting
import BarometerService
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import PressureHistory
import PressureUnits
import Synchronization
import Testing
import WatchTransfer

// A background refresh cancelled while its report waits behind one the session never takes. Apart from
// the other tests of the sender, as it needs an executor of its own to know that the report is queued.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportCancellationTests {
    @Test func aReportCancelledBeforeItsTurnEndsAtOnceAndIsNeverSent() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reads = Mutex(0)
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask {
                    let read = reads.withLock { reads in
                        reads += 1
                        return reads
                    }
                    return [PressureReading(
                        pressure: Measurement(value: 1_010 + Double(read), unit: .hectopascals),
                        timestamp: hour,
                        source: .weather
                    )]
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            let started = SingleValueSubject<Void>()
            let release = SingleValueSubject<Void>()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in
                DeferredTask {
                    try? started.send()
                    try await release.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let executor: QueueExecutor = .queue(label: "aReportCancelledBeforeItsTurn")
            let outcome = Mutex<Result<PressureReport?, any Error>?>(nil)

            let sut = Container.pressureReportSender()
            let first = Task { try await sut.newestReport().execute() }
            try await started.execute()
            let second = Task(executorPreference: executor) {
                do {
                    let report = try await sut.newestReport().execute(executorPreference: executor)
                    outcome.withLock { $0 = .success(report) }
                } catch {
                    outcome.withLock { $0 = .failure(error) }
                }
            }
            // Each turn of the serial queue lets the second take its next step; it is queued after a few.
            for _ in 0 ..< 100 {
                await Task(executorPreference: executor) {}.value
            }
            let early = outcome.withLock { $0 != nil }
            second.cancel()
            // The first is still blocked, as it is let go below.
            try? await wait(until: outcome.withLock { $0 != nil }, timeout: .seconds(5))
            let actual = outcome.withLock { $0 }
            try release.send()
            let sentFirst = try await first.value
            let sentAfter = try await sut.newestReport().execute()

            #expect(!early)
            #expect(throws: CancellationError.self) { try actual?.get() }
            #expect(sentFirst?.pressure == Measurement(value: 1_011, unit: .hectopascals))
            #expect(sentAfter?.pressure == Measurement(value: 1_012, unit: .hectopascals))
            verify(session).updateApplicationContext(.any).called(.exactly(2))
        }
    }
}
#endif
