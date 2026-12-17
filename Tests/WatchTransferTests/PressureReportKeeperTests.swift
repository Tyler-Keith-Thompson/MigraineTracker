import Afluent
import DependencyInjection
import Foundation
import Mockable
import Testing
import WatchTransfer

// The keeper with the real report receiver over a mocked session, whose contexts each test yields,
// the real store in memory, or a mocked one where a test makes it fail, and the reload mocked. A test
// waits for each report to be kept through a reload the mock answers into a stream, or, where the
// order of the keep and the reload is the rule, holds the keep open on a subject it sends.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportKeeperTests {
    @Test func eachReportTheIPhoneSendsIsKeptForTheComplications() async throws {
        try await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            Container.pressureReportKeeper.useProduction()
            Container.pressureReportStore.useProduction()
            let first = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .low
            )
            let expected = PressureReport(
                pressure: Measurement(value: 1_012.5, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_350_400),
                threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
                unit: .hectopascals,
                risk: .high
            )
            let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(contexts)
            Container.watchSession.register { session }
            let (reloads, reloaded) = AsyncStream<Void>.makeStream()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willProduce { reloaded.yield() }
            Container.watchTransferTimelineReloader.register { timelines }
            let receiver = Container.pressureReportReceiver()
            let store = Container.pressureReportStore()

            let sut = Container.pressureReportKeeper()
            let receiving = Task { await receiver.run() }
            let keeping = Task { await sut.run() }
            var reload = reloads.makeAsyncIterator()
            context.yield(first.applicationContext)
            await reload.next()
            context.yield(expected.applicationContext)
            await reload.next()
            let actual = try await store.newest().execute()
            context.finish()
            await receiving.value
            await keeping.value

            #expect(actual == expected)
            verify(timelines).reloadAllTimelines().called(2)
        }
    }

    @Test func theComplicationsReloadOnlyOnceTheReportIsKept() async throws {
        try await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            Container.pressureReportKeeper.useProduction()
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
            let keepStarted = SingleValueSubject<Void>()
            let release = SingleValueSubject<Void>()
            let store = MockPressureReportStore()
            given(store).keep(.any).willProduce { _ in
                DeferredTask {
                    try? keepStarted.send()
                    try await release.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureReportStore.register { store }
            let (reloads, reloaded) = AsyncStream<Void>.makeStream()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willProduce { reloaded.yield() }
            Container.watchTransferTimelineReloader.register { timelines }
            let receiver = Container.pressureReportReceiver()

            let sut = Container.pressureReportKeeper()
            let receiving = Task { await receiver.run() }
            let keeping = Task { await sut.run() }
            var reload = reloads.makeAsyncIterator()
            context.yield(report.applicationContext)
            try await keepStarted.execute()
            verify(timelines).reloadAllTimelines().called(.never)
            try release.send()
            await reload.next()
            context.finish()
            await receiving.value
            await keeping.value

            verify(store).keep(.value(report)).called(1)
            verify(timelines).reloadAllTimelines().called(1)
        }
    }

    @Test func aKeeperCancelledWhileItKeepsAReportEndsWithoutAReload() async throws {
        try await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            Container.pressureReportKeeper.useProduction()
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
            let keepStarted = SingleValueSubject<Void>()
            // Never sent: the keep ends only by the keeper's cancellation.
            let release = SingleValueSubject<Void>()
            let store = MockPressureReportStore()
            given(store).keep(.any).willProduce { _ in
                DeferredTask {
                    try? keepStarted.send()
                    try await release.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureReportStore.register { store }
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            let receiver = Container.pressureReportReceiver()

            let sut = Container.pressureReportKeeper()
            let receiving = Task { await receiver.run() }
            let keeping = Task { await sut.run() }
            context.yield(report.applicationContext)
            try await keepStarted.execute()
            keeping.cancel()
            await keeping.value
            context.finish()
            await receiving.value

            verify(store).keep(.value(report)).called(1)
            verify(timelines).reloadAllTimelines().called(.never)
        }
    }

    @Test func aReportThatCantBeKeptAsksNoReloadAndTheNextIsKept() async throws {
        await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            Container.pressureReportKeeper.useProduction()
            let failing = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let next = PressureReport(
                pressure: Measurement(value: 1_012.5, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_350_400),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(contexts)
            Container.watchSession.register { session }
            let (attempts, attempted) = AsyncStream<Void>.makeStream()
            let store = MockPressureReportStore()
            given(store).keep(.value(failing)).willProduce { _ in
                DeferredTask {
                    attempted.yield()
                    throw PressureReportStoreError.cannotSave
                }
                .eraseToAnyUnitOfWork()
            }
            given(store).keep(.value(next)).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.pressureReportStore.register { store }
            let (reloads, reloaded) = AsyncStream<Void>.makeStream()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willProduce { reloaded.yield() }
            Container.watchTransferTimelineReloader.register { timelines }
            let receiver = Container.pressureReportReceiver()

            let sut = Container.pressureReportKeeper()
            let receiving = Task { await receiver.run() }
            let keeping = Task { await sut.run() }
            var attempt = attempts.makeAsyncIterator()
            var reload = reloads.makeAsyncIterator()
            context.yield(failing.applicationContext)
            await attempt.next()
            context.yield(next.applicationContext)
            await reload.next()
            context.finish()
            await receiving.value
            await keeping.value

            verify(store).keep(.value(next)).called(1)
            verify(timelines).reloadAllTimelines().called(1)
        }
    }

    @Test func theKeeperEndsWhenTheReceiverEnds() async {
        await withTestContainer {
            Container.pressureReportReceiver.useProduction()
            Container.pressureReportKeeper.useProduction()
            Container.pressureReportStore.useProduction()
            let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(contexts)
            Container.watchSession.register { session }
            let timelines = MockTimelineReloader()
            Container.watchTransferTimelineReloader.register { timelines }
            let receiver = Container.pressureReportReceiver()

            let sut = Container.pressureReportKeeper()
            let receiving = Task { await receiver.run() }
            let keeping = Task { await sut.run() }
            context.finish()
            await receiving.value
            await keeping.value

            verify(timelines).reloadAllTimelines().called(.never)
        }
    }
}
