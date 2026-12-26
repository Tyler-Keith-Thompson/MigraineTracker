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

// The iPhone's answers to the watch, half past the hour, with the session, the history and the sender
// mocked and the fill the test's own: each test yields a message whose answers it collects, so one
// answered twice or not at all shows.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportResponderTests {
    static let readingsWithoutWeather: [[PressureReading]] = {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let pressure = Measurement(value: 1_018, unit: UnitPressure.hectopascals)
        return [
            [],
            [PressureReading(pressure: pressure, timestamp: hour, source: .barometer, retrievedAt: hour.addingTimeInterval(1_800))]
        ]
    }()

    // However long ago it was retrieved, or with no time of it: no fill asks for that hour again yet.
    @Test(arguments: [0, 60, 1_800, nil] as [TimeInterval?])
    func weatherOfTheCurrentHourIsAnsweredWithoutAFill(retrieved: TimeInterval?) async {
        await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour.addingTimeInterval(1_800)
            )
            let history = MockPressureHistoryStore()
            let fresh = PressureReading(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                retrievedAt: retrieved.map(hour.addingTimeInterval)
            )
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [fresh] }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { report }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let answers = Mutex<[[String: Data]]>([])
            let fills = Mutex(0)
            message.yield(WatchMessage(contents: PressureReportRequest.message) { answer in answers.withLock { $0.append(answer) } })
            message.finish()
            let expected = [report.applicationContext]

            let sut = Container.pressureReportResponder()
            await sut.run(filling: {
                DeferredTask { fills.withLock { $0 += 1 } }.eraseToAnyUnitOfWork()
            })

            #expect(answers.withLock { $0 } == expected)
            #expect(fills.withLock { $0 } == 0)
        }
    }

    // None, and a barometer's.
    @Test(arguments: readingsWithoutWeather) func anHourWithoutWeatherIsFilledBeforeTheAnswer(readings: [PressureReading]) async {
        await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour.addingTimeInterval(1_800)
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { readings }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let sender = MockPressureReportSender()
            let steps = Mutex<[String]>([])
            given(sender).newestReport().willProduce {
                DeferredTask {
                    steps.withLock { $0.append("report") }
                    return report
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureReportSender.register { sender }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let answers = Mutex<[[String: Data]]>([])
            message.yield(WatchMessage(contents: PressureReportRequest.message) { answer in answers.withLock { $0.append(answer) } })
            message.finish()
            let expected = ["fill", "report"]

            let sut = Container.pressureReportResponder()
            await sut.run(filling: {
                DeferredTask { steps.withLock { $0.append("fill") } }.eraseToAnyUnitOfWork()
            })

            #expect(steps.withLock { $0 } == expected)
            #expect(answers.withLock { $0 } == [report.applicationContext])
        }
    }

    @Test func theHistoryIsReadFromTheHourHoldingNow() async {
        await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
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
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { report }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let answers = Mutex<[[String: Data]]>([])
            let fills = Mutex(0)
            message.yield(WatchMessage(contents: PressureReportRequest.message) { answer in answers.withLock { $0.append(answer) } })
            message.finish()
            let expected = DateInterval(start: hour, end: hour.addingTimeInterval(1_800))

            let sut = Container.pressureReportResponder()
            await sut.run(filling: {
                DeferredTask { fills.withLock { $0 += 1 } }.eraseToAnyUnitOfWork()
            })

            verify(history).readings(in: .value(expected)).called(.once)
            #expect(fills.withLock { $0 } == 1)
        }
    }

    @Test func aHistoryThatCannotBeReadIsFilledBeforeTheAnswer() async {
        await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour.addingTimeInterval(1_800)
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { report }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let answers = Mutex<[[String: Data]]>([])
            let fills = Mutex(0)
            message.yield(WatchMessage(contents: PressureReportRequest.message) { answer in answers.withLock { $0.append(answer) } })
            message.finish()
            let expected = [report.applicationContext]

            let sut = Container.pressureReportResponder()
            await sut.run(filling: {
                DeferredTask { fills.withLock { $0 += 1 } }.eraseToAnyUnitOfWork()
            })

            #expect(answers.withLock { $0 } == expected)
            #expect(fills.withLock { $0 } == 1)
        }
    }

    @Test func aFillThatFailsIsStillAnswered() async {
        await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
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
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { report }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let answers = Mutex<[[String: Data]]>([])
            message.yield(WatchMessage(contents: PressureReportRequest.message) { answer in answers.withLock { $0.append(answer) } })
            message.finish()
            let expected = [report.applicationContext]

            let sut = Container.pressureReportResponder()
            await sut.run(filling: { DeferredTask { throw PressureHistoryError.cannotSave }.eraseToAnyUnitOfWork() })

            #expect(answers.withLock { $0 } == expected)
        }
    }

    @Test func aFillThatTakesOverTenSecondsIsAnsweredWithoutAndRunsOn() async throws {
        try await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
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
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { report }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let answers = Mutex<[[String: Data]]>([])
            message.yield(WatchMessage(contents: PressureReportRequest.message) { answer in answers.withLock { $0.append(answer) } })
            message.finish()
            let release = SingleValueSubject<Void>()
            let filled = SingleValueSubject<Bool>()
            let expected = [report.applicationContext]

            let sut = Container.pressureReportResponder()
            let running = Task {
                await sut.run(filling: {
                    DeferredTask {
                        try await release.execute()
                        try? filled.send(!Task.isCancelled)
                    }
                    .eraseToAnyUnitOfWork()
                })
            }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(9))
            let early = answers.withLock { $0 }
            await clock.advance(by: .seconds(1))
            await running.value
            let actual = answers.withLock { $0 }
            try release.send()
            let ranOn = try await filled.execute()

            #expect(early.isEmpty)
            #expect(actual == expected)
            #expect(ranOn)
        }
    }

    @Test func withNoReportTheAnswerIsEmpty() async {
        await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            _ = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour.addingTimeInterval(1_800)
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { nil }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let answers = Mutex<[[String: Data]]>([])
            message.yield(WatchMessage(contents: PressureReportRequest.message) { answer in answers.withLock { $0.append(answer) } })
            message.finish()
            let expected = [[String: Data]()]

            let sut = Container.pressureReportResponder()
            await sut.run(filling: { DeferredTask {}.eraseToAnyUnitOfWork() })

            #expect(answers.withLock { $0 } == expected)
        }
    }

    @Test func aMessageThatIsNoRequestIsAnsweredWithNothingAndFillsNothing() async {
        await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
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
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { report }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let answers = Mutex<[[String: Data]]>([])
            let fills = Mutex(0)
            message.yield(WatchMessage(contents: ["pressure": Data([1])]) { answer in answers.withLock { $0.append(answer) } })
            message.finish()
            let expected = [[String: Data]()]

            let sut = Container.pressureReportResponder()
            await sut.run(filling: {
                DeferredTask { fills.withLock { $0 += 1 } }.eraseToAnyUnitOfWork()
            })

            #expect(answers.withLock { $0 } == expected)
            #expect(fills.withLock { $0 } == 0)
            verify(sender).newestReport().called(.never)
        }
    }

    @Test func aRequestWaitingForItsFillHoldsUpNoOther() async throws {
        try await withTestContainer {
            Container.pressureReportResponder.useProduction()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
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
            let sender = MockPressureReportSender()
            given(sender).newestReport().willProduce { DeferredTask { report }.eraseToAnyUnitOfWork() }
            Container.pressureReportSender.register { sender }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(1_800))
            Container.migraineLogClock.register { wallClock }
            let (messages, message) = AsyncStream<WatchMessage>.makeStream()
            let session = MockWatchSession()
            given(session).receivedMessages.willReturn(messages)
            Container.watchSession.register { session }
            let answers = Mutex<[[String: Data]]>([])
            message.yield(WatchMessage(contents: PressureReportRequest.message) { answer in answers.withLock { $0.append(answer) } })
            let other = SingleValueSubject<[String: Data]>()
            message.yield(WatchMessage(contents: [:]) { answer in try? other.send(answer) })
            message.finish()
            let release = SingleValueSubject<Void>()

            let sut = Container.pressureReportResponder()
            let running = Task { await sut.run(filling: { release.eraseToAnyUnitOfWork() }) }
            let actual = try await other.execute()
            let waiting = answers.withLock { $0 }
            try release.send()
            await running.value

            #expect(actual.isEmpty)
            #expect(waiting.isEmpty)
            #expect(answers.withLock { $0 } == [report.applicationContext])
        }
    }
}
