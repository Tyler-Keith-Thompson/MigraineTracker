import Afluent
import AfluentTesting
import BarometerService
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import PressureHistory
import PressureUnits
import Synchronization
import Testing
import WatchTransfer

// The time the iPhone holds in the background while it answers the watch: the seam's block, called by the
// test as the system calls it, on a thread of its own, with the history empty so each request fills.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportResponderExpiryTests {
    // The system's time ends when its block returns, so the block, called on a thread of its own as the
    // system does, returns only once the message was answered.
    @Test func theSystemsTimeIsHeldUntilTheAnswer() async throws {
        try await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour.addingTimeInterval(1_800)
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { report }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let events = Mutex<[String]>([])
            let returned = SingleValueSubject<Void>()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willProduce { _, block in
                Thread.detachNewThread {
                    block(false)
                    events.withLock { $0.append("returned") }
                    try? returned.send()
                }
            }
            Container.expiringActivity.register { activity }
            message.yield(WatchMessage(contents: PressureReportRequest.message) { _ in events.withLock { $0.append("answered") } })
            message.finish()
            let release = SingleValueSubject<Void>()
            let expected = ["answered", "returned"]

            let sut = Container.pressureReportResponder()
            let running = Task { await sut.run(filling: { release.eraseToAnyUnitOfWork() }) }
            let early = (try? await wait(until: events.withLock { !$0.isEmpty }, timeout: .milliseconds(200))) != nil
            try release.send()
            await running.value
            try await returned.execute()

            #expect(!early)
            #expect(events.withLock { $0 } == expected)
            verify(activity).perform(reason: .any, .any).called(.once)
        }
    }

    // The block may first be called once the message was answered, and then it returns at once.
    @Test func aMessageThatIsNoRequestLetsTheSystemsTimeGo() async throws {
        try await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour.addingTimeInterval(1_800)
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { report }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let block = SingleValueSubject<@Sendable (Bool) -> Void>()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willProduce { _, work in try? block.send(work) }
            Container.expiringActivity.register { activity }
            message.yield(WatchMessage(contents: [:]) { _ in })
            message.finish()
            let returned = SingleValueSubject<Void>()

            let sut = Container.pressureReportResponder()
            await sut.run(filling: { DeferredTask {}.eraseToAnyUnitOfWork() })
            let work = try await block.execute()
            Thread.detachNewThread {
                work(false)
                try? returned.send()
            }

            try await returned.execute()
        }
    }

    // The clock stands still, so neither the fill's ten seconds nor the report's one passes. The fill runs on.
    @Test func onceTheSystemsTimeRunsOutTheFillIsWaitedForNoLonger() async throws {
        try await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour.addingTimeInterval(1_800)
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { report }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let block = SingleValueSubject<@Sendable (Bool) -> Void>()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willProduce { _, work in try? block.send(work) }
            Container.expiringActivity.register { activity }
            let answers = Mutex<[[String: Data]]>([])
            message.yield(WatchMessage(contents: PressureReportRequest.message) { answer in answers.withLock { $0.append(answer) } })
            message.finish()
            let filling = SingleValueSubject<Void>()
            let release = SingleValueSubject<Void>()
            let filled = SingleValueSubject<Bool>()
            let expected = [report.applicationContext]

            let sut = Container.pressureReportResponder()
            let running = Task {
                await sut.run(filling: {
                    DeferredTask {
                        try? filling.send()
                        try await release.execute()
                        try? filled.send(!Task.isCancelled)
                    }
                    .eraseToAnyUnitOfWork()
                })
            }
            try await filling.execute()
            let work = try await block.execute()
            Thread.detachNewThread { work(true) }
            try? await wait(until: answers.withLock { !$0.isEmpty }, timeout: .seconds(5))
            let actual = answers.withLock { $0 }
            running.cancel()
            await running.value
            try release.send()
            let ranOn = try await filled.execute()

            #expect(actual == expected)
            #expect(answers.withLock { $0 } == expected)
            #expect(ranOn)
        }
    }

    // As when another report holds the queue. The block that tells of it holds what time is left until the
    // answer went.
    @Test func aReportThatCannotBeMadeOnceTheTimeRanOutIsAnsweredWithNothing() async throws {
        try await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour.addingTimeInterval(1_800)
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let making = SingleValueSubject<Void>()
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce {
                DeferredTask {
                    try? making.send()
                    try await SingleValueSubject<Void>().execute()
                    return report
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureReportSender.register { sender }
            let block = SingleValueSubject<@Sendable (Bool) -> Void>()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willProduce { _, work in try? block.send(work) }
            Container.expiringActivity.register { activity }
            let answers = Mutex<[[String: Data]]>([])
            message.yield(WatchMessage(contents: PressureReportRequest.message) { answer in answers.withLock { $0.append(answer) } })
            message.finish()
            let returned = SingleValueSubject<Void>()
            let expected = [[String: Data]()]

            let sut = Container.pressureReportResponder()
            let running = Task { await sut.run(filling: { DeferredTask {}.eraseToAnyUnitOfWork() }) }
            try await making.execute()
            let work = try await block.execute()
            Thread.detachNewThread {
                work(true)
                try? returned.send()
            }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .milliseconds(999))
            let early = answers.withLock { $0 }
            let isReleasedEarly = returned.isCompleted
            await clock.advance(by: .milliseconds(1))
            await running.value
            try await returned.execute()

            #expect(early.isEmpty)
            #expect(!isReleasedEarly)
            #expect(answers.withLock { $0 } == expected)
        }
    }
}
