import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import Mockable
import PressureUnits
import Synchronization
import Testing
import WatchTransfer

// The watch's asking for a report as its app opens, with the real receiver, which holds one already,
// and the session mocked to answer, to fail or to say nothing.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportRequesterTests {
    @Test func theIPhonesAnswerBecomesTheNewestReport() async {
        await withTestContainer {
            Container.pressureReportRequester.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let held = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: Date(timeIntervalSince1970: 1_797_347_000)
            )
            let answer = PressureReport(
                pressure: Measurement(value: 1_012, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_361_200),
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: Date(timeIntervalSince1970: 1_797_361_500)
            )
            let session = MockWatchSession()
            given(session).sendMessage(.any).willProduce { _ in DeferredTask { answer.applicationContext }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let receiver = Container.pressureReportReceiver()
            receiver.receive(held.applicationContext)

            let sut = Container.pressureReportRequester()
            await sut.request()

            #expect(receiver.newestReport == answer)
            verify(session).sendMessage(.value(PressureReportRequest.message)).called(.once)
            verify(session).sendMessage(.any).called(.once)
        }
    }

    @Test(arguments: [WatchSessionError.unreachable, .messageNotAnswered, .notActivated, .unsupported])
    func anIPhoneThatDoesNotAnswerLeavesTheReportHeld(error: WatchSessionError) async {
        await withTestContainer {
            Container.pressureReportRequester.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let held = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: Date(timeIntervalSince1970: 1_797_347_000)
            )
            let session = MockWatchSession()
            given(session).sendMessage(.any).willProduce { _ in DeferredTask { throw error }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let receiver = Container.pressureReportReceiver()
            receiver.receive(held.applicationContext)

            let sut = Container.pressureReportRequester()
            await sut.request()

            #expect(receiver.newestReport == held)
        }
    }

    @Test(arguments: [[String: Data](), ["pressure": Data([1])]])
    func anEmptyOrMalformedAnswerLeavesTheReportHeld(answer: [String: Data]) async {
        await withTestContainer {
            Container.pressureReportRequester.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let held = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: Date(timeIntervalSince1970: 1_797_347_000)
            )
            let session = MockWatchSession()
            given(session).sendMessage(.any).willProduce { _ in DeferredTask { answer }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let receiver = Container.pressureReportReceiver()
            receiver.receive(held.applicationContext)

            let sut = Container.pressureReportRequester()
            await sut.request()

            #expect(receiver.newestReport == held)
        }
    }

    @Test func noAnswerWithinFifteenSecondsLeavesTheReportHeld() async throws {
        try await withTestContainer {
            Container.pressureReportRequester.useProduction()
            Container.pressureReportReceiver.useProduction()
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let held = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: Date(timeIntervalSince1970: 1_797_347_000)
            )
            let session = MockWatchSession()
            given(session).sendMessage(.any).willProduce { _ in SingleValueSubject<[String: Data]>().eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let receiver = Container.pressureReportReceiver()
            receiver.receive(held.applicationContext)
            let ended = Mutex(false)

            let sut = Container.pressureReportRequester()
            let asking = Task {
                await sut.request()
                ended.withLock { $0 = true }
            }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(14))
            let endedEarly = ended.withLock { $0 }
            await clock.advance(by: .seconds(1))
            await asking.value

            #expect(!endedEarly)
            #expect(receiver.newestReport == held)
        }
    }
}
