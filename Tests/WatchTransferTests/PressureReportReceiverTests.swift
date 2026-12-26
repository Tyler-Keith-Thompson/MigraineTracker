import Afluent
import DependencyInjection
import Foundation
import Mockable
import PressureUnits
import Testing
import WatchTransfer

// The watch's report receiver with the session mocked: each test yields the contexts the iPhone sent
// into the session's stream, and reads the reports a screen would.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportReceiverTests {
    @Test func aScreenReadingAlreadyGetsEachReportAsItArrives() async throws {
        try await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            let first = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let second = PressureReport(
                pressure: Measurement(value: 1_016, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_350_400),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(contexts)
            Container.watchSession.register { session }
            let expected = [first, second]

            let sut = Container.pressureReportReceiver()
            let running = Task { await sut.run() }
            var reports = sut.reports().makeAsyncIterator()
            context.yield(first.applicationContext)
            let actualFirst = try #require(await reports.next())
            context.yield(second.applicationContext)
            let actualSecond = try #require(await reports.next())
            context.finish()
            await running.value

            #expect([actualFirst, actualSecond] == expected)
        }
    }

    @Test func aScreenThatAppearsGetsTheNewestReportFirst() async {
        await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(contexts)
            Container.watchSession.register { session }

            let sut = Container.pressureReportReceiver()
            let running = Task { await sut.run() }
            var waiting = sut.reports().makeAsyncIterator()
            context.yield(report.applicationContext)
            _ = await waiting.next()
            var appearing = sut.reports().makeAsyncIterator()
            let actual = await appearing.next()
            context.finish()
            await running.value

            #expect(actual == report)
        }
    }

    @Test func aContextThatHoldsNoReportLeavesTheNewestAsItWas() async throws {
        try await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let next = PressureReport(
                pressure: Measurement(value: 1_016, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_350_400),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(contexts)
            Container.watchSession.register { session }
            let expected = [report, next]

            let sut = Container.pressureReportReceiver()
            let running = Task { await sut.run() }
            var reports = sut.reports().makeAsyncIterator()
            context.yield(report.applicationContext)
            let actualFirst = try #require(await reports.next())
            context.yield(["pressure": Data([1])])
            context.yield(next.applicationContext)
            let actualSecond = try #require(await reports.next())
            context.finish()
            await running.value

            #expect([actualFirst, actualSecond] == expected)
        }
    }

    @Test func nothingArrivesBeforeTheFirstReportAndTheReportsEndWithTheDeliveries() async {
        await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
            context.finish()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(contexts)
            Container.watchSession.register { session }
            let expected: [PressureReport] = []

            let sut = Container.pressureReportReceiver()
            let reports = sut.reports()
            await sut.run()
            var actual: [PressureReport] = []
            for await report in reports {
                actual.append(report)
            }

            #expect(actual == expected)
        }
    }

    @Test func runningDoesNotActivateTheSession() async {
        await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
            context.finish()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(contexts)
            Container.watchSession.register { session }

            let sut = Container.pressureReportReceiver()
            await sut.run()

            verify(session).activate().called(.never)
        }
    }

    // The app runs the receiver it resolves at launch, and each screen reads the one it resolves.
    @Test func theReceiverTheAppRunsIsTheOneTheScreenReads() async throws {
        try await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(contexts)
            Container.watchSession.register { session }
            let launched = Container.pressureReportReceiver()
            let running = Task { await launched.run() }
            let expected = report

            let sut = Container.pressureReportReceiver()
            var reports = sut.reports().makeAsyncIterator()
            context.yield(report.applicationContext)
            let actual = try #require(await reports.next())
            context.finish()
            await running.value

            #expect(actual == expected)
        }
    }

    // A context and a transfer to the watch face can arrive in either order.
    @Test func aReportSentBeforeTheOneHeldIsPassedOver() {
        withTestContainer {
            Container.pressureReportReceiver.useProduction()
            Container.watchSession.register { MockWatchSession() }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let older = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour.addingTimeInterval(60)
            )
            let newer = PressureReport(
                pressure: Measurement(value: 1_016, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour.addingTimeInterval(61)
            )

            let sut = Container.pressureReportReceiver()
            sut.receive(newer.applicationContext)
            sut.receive(older.applicationContext)

            #expect(sut.newestReport == newer)
        }
    }

    // Two sent at one moment, and one either side that doesn't say, as from an earlier iPhone app.
    @Test(arguments: [(TimeInterval?.some(60), TimeInterval?.some(60)), (60, nil), (nil, 60), (nil, nil)])
    func aReportNotKnownToBeOlderIsTakenAsItArrives(held: TimeInterval?, arriving: TimeInterval?) {
        withTestContainer {
            Container.pressureReportReceiver.useProduction()
            Container.watchSession.register { MockWatchSession() }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let first = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: held.map(hour.addingTimeInterval)
            )
            let second = PressureReport(
                pressure: Measurement(value: 1_016, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: arriving.map(hour.addingTimeInterval)
            )

            let sut = Container.pressureReportReceiver()
            sut.receive(first.applicationContext)
            sut.receive(second.applicationContext)

            #expect(sut.newestReport == second)
        }
    }

    // The context and the transfer to the watch face hold the same report.
    @Test func aReportThatArrivesTwiceReachesTheScreenOnce() async {
        await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            Container.watchSession.register { MockWatchSession() }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let first = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                sentAt: hour
            )
            let second = first.sent(at: hour.addingTimeInterval(1))
            let expected = [first, second]

            let sut = Container.pressureReportReceiver()
            sut.receive(first.applicationContext)
            var reports = sut.reports().makeAsyncIterator()
            let actualFirst = await reports.next()
            sut.receive(first.applicationContext)
            sut.receive(second.applicationContext)
            let actualSecond = await reports.next()

            #expect([actualFirst, actualSecond] == expected)
        }
    }

    @Test func beforeAReportThereIsNoNewest() {
        withTestContainer {
            Container.pressureReportReceiver.useProduction()
            Container.watchSession.register { MockWatchSession() }

            let sut = Container.pressureReportReceiver()
            sut.receive(["pressure": Data([1])])

            #expect(sut.newestReport == nil)
        }
    }
}
