import Afluent
import DependencyInjection
import Foundation
import Mockable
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
}
