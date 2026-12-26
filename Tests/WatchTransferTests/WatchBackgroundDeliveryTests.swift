import Afluent
import AfluentTesting
import DependencyInjection
import Foundation
import Mockable
import PressureUnits
import Synchronization
import Testing
import WatchTransfer

// The watch app's time in the background, with the real receiver, keeper and delivery queue over a
// mocked session, store and reload.
@Suite(.timeLimit(.minutes(1)))
struct WatchBackgroundDeliveryTests {
    // The keep is held open, so a task that ended before it, or before the reload, shows.
    @Test func aReportDeliveredInTheBackgroundIsKeptAndDrawnBeforeTheTaskEnds() async throws {
        try await withTestContainer {
            Container.watchBackgroundDelivery.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.pressureReportKeeper.useProduction()
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let queue = DeliveryQueue(keeping: .newest)
            let (pending, isPending) = AsyncStream<Bool>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(queue.deliveries)
            given(session).contentPending().willReturn(pending)
            given(session).deliveriesHandled().willProduce { queue.handled().eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let keepStarted = SingleValueSubject<Void>()
            let release = SingleValueSubject<Void>()
            let steps = Mutex<[String]>([])
            let store = MockPressureReportStore()
            given(store).keep(.any).willProduce { _ in
                DeferredTask {
                    try? keepStarted.send()
                    try await release.execute()
                    steps.withLock { $0.append("kept") }
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureReportStore.register { store }
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willProduce { steps.withLock { $0.append("reloaded") } }
            Container.watchTransferTimelineReloader.register { timelines }
            let receiver = Container.pressureReportReceiver()
            let keeper = Container.pressureReportKeeper()
            let receiving = Task { await receiver.run() }
            let keeping = Task { await keeper.run() }
            let expected = ["kept", "reloaded", "ended"]

            let sut = Container.watchBackgroundDelivery()
            let background = Task {
                await sut.complete()
                steps.withLock { $0.append("ended") }
            }
            isPending.yield(true)
            queue.deliver(report.applicationContext)
            isPending.yield(false)
            try await keepStarted.execute()
            let early = (try? await wait(until: steps.withLock { !$0.isEmpty }, timeout: .milliseconds(200))) != nil
            try release.send()
            await background.value
            receiving.cancel()
            keeping.cancel()

            #expect(!early)
            #expect(steps.withLock { $0 } == expected)
        }
    }

    @Test func theTaskWaitsWhileTheSessionHasDeliveriesPending() async {
        await withTestContainer {
            Container.watchBackgroundDelivery.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.pressureReportKeeper.useProduction()
            let queue = DeliveryQueue(keeping: .newest)
            let (pending, isPending) = AsyncStream<Bool>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(queue.deliveries)
            given(session).contentPending().willReturn(pending)
            given(session).deliveriesHandled().willProduce { queue.handled().eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let steps = Mutex<[String]>([])
            let store = MockPressureReportStore()
            given(store).keep(.any).willProduce { _ in
                DeferredTask {
                    steps.withLock { $0.append("kept") }
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureReportStore.register { store }
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willProduce { steps.withLock { $0.append("reloaded") } }
            Container.watchTransferTimelineReloader.register { timelines }
            let receiver = Container.pressureReportReceiver()
            let keeper = Container.pressureReportKeeper()
            let receiving = Task { await receiver.run() }
            let keeping = Task { await keeper.run() }

            let sut = Container.watchBackgroundDelivery()
            let background = Task {
                await sut.complete()
                steps.withLock { $0.append("ended") }
            }
            isPending.yield(true)
            let early = (try? await wait(until: steps.withLock { !$0.isEmpty }, timeout: .milliseconds(200))) != nil
            isPending.yield(false)
            await background.value
            receiving.cancel()
            keeping.cancel()

            #expect(!early)
            #expect(steps.withLock { $0 } == ["ended"])
        }
    }

    @Test func aReportThatCannotBeKeptStillEndsTheTask() async {
        await withTestContainer {
            Container.watchBackgroundDelivery.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.pressureReportKeeper.useProduction()
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let queue = DeliveryQueue(keeping: .newest)
            let (pending, isPending) = AsyncStream<Bool>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(queue.deliveries)
            given(session).contentPending().willReturn(pending)
            given(session).deliveriesHandled().willProduce { queue.handled().eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let keepStarted = SingleValueSubject<Void>()
            let steps = Mutex<[String]>([])
            let store = MockPressureReportStore()
            given(store).keep(.any).willProduce { _ in
                DeferredTask {
                    try? keepStarted.send()
                    throw PressureReportStoreError.cannotSave
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureReportStore.register { store }
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willProduce { steps.withLock { $0.append("reloaded") } }
            Container.watchTransferTimelineReloader.register { timelines }
            let receiver = Container.pressureReportReceiver()
            let keeper = Container.pressureReportKeeper()
            let receiving = Task { await receiver.run() }
            let keeping = Task { await keeper.run() }
            isPending.yield(false)
            queue.deliver(report.applicationContext)

            let sut = Container.watchBackgroundDelivery()
            await sut.complete()
            receiving.cancel()
            keeping.cancel()

            #expect(steps.withLock { $0 }.isEmpty)
            verify(store).keep(.value(report)).called(.once)
        }
    }

    @Test func aSessionThatNeverActivatesEndsTheTask() async {
        await withTestContainer {
            Container.watchBackgroundDelivery.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.pressureReportKeeper.useProduction()
            let queue = DeliveryQueue(keeping: .newest)
            let (pending, isPending) = AsyncStream<Bool>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(queue.deliveries)
            given(session).contentPending().willReturn(pending)
            given(session).deliveriesHandled().willProduce { queue.handled().eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let steps = Mutex<[String]>([])
            let store = MockPressureReportStore()
            given(store).keep(.any).willProduce { _ in
                DeferredTask {
                    steps.withLock { $0.append("kept") }
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureReportStore.register { store }
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willProduce { steps.withLock { $0.append("reloaded") } }
            Container.watchTransferTimelineReloader.register { timelines }
            let receiver = Container.pressureReportReceiver()
            let keeper = Container.pressureReportKeeper()
            let receiving = Task { await receiver.run() }
            let keeping = Task { await keeper.run() }
            isPending.finish()

            let sut = Container.watchBackgroundDelivery()
            await sut.complete()
            receiving.cancel()
            keeping.cancel()

            verify(store).keep(.any).called(.never)
        }
    }

    @Test func aTaskTheSystemEndsStopsWaiting() async throws {
        try await withTestContainer {
            Container.watchBackgroundDelivery.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.pressureReportKeeper.useProduction()
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let queue = DeliveryQueue(keeping: .newest)
            let (pending, isPending) = AsyncStream<Bool>.makeStream()
            let session = MockWatchSession()
            given(session).receivedApplicationContext.willReturn(queue.deliveries)
            given(session).contentPending().willReturn(pending)
            given(session).deliveriesHandled().willProduce { queue.handled().eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let keepStarted = SingleValueSubject<Void>()
            let release = SingleValueSubject<Void>()
            let steps = Mutex<[String]>([])
            let store = MockPressureReportStore()
            given(store).keep(.any).willProduce { _ in
                DeferredTask {
                    try? keepStarted.send()
                    try await release.execute()
                    steps.withLock { $0.append("kept") }
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureReportStore.register { store }
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willProduce { steps.withLock { $0.append("reloaded") } }
            Container.watchTransferTimelineReloader.register { timelines }
            let receiver = Container.pressureReportReceiver()
            let keeper = Container.pressureReportKeeper()
            let receiving = Task { await receiver.run() }
            let keeping = Task { await keeper.run() }
            queue.deliver(report.applicationContext)
            isPending.yield(false)

            let sut = Container.watchBackgroundDelivery()
            let background = Task { await sut.complete() }
            try await keepStarted.execute()
            background.cancel()
            await background.value
            receiving.cancel()
            keeping.cancel()

            #expect(steps.withLock { $0 }.isEmpty)
        }
    }

    @Test func theTaskWaitsUntilEveryDeliveryWasDealtWith() async throws {
        try await withTestContainer {
            Container.watchBackgroundDelivery.useProduction()
            let release = SingleValueSubject<Void>()
            let session = MockWatchSession()
            given(session).contentPending().willProduce { AsyncStream { $0.finish() } }
            given(session).deliveriesHandled().willProduce { release.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let keeper = MockPressureReportKeeper()
            given(keeper).waitUntilNewestKept().willReturn()
            Container.pressureReportKeeper.register { keeper }
            let ended = Mutex(false)

            let sut = Container.watchBackgroundDelivery()
            let background = Task {
                await sut.complete()
                ended.withLock { $0 = true }
            }
            let early = (try? await wait(until: ended.withLock { $0 }, timeout: .milliseconds(200))) != nil
            try release.send()
            await background.value

            #expect(!early)
            verify(keeper).waitUntilNewestKept().called(.once)
        }
    }
}
