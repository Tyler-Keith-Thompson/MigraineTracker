import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import Mockable
import PressureHistory
import Synchronization
import Testing
@testable import HistoryBackfill

// When the schedule compacts the history: once after the open app's first fill, and after the fill
// in each background refresh. The mocked fill and store write what they did, in order, to a log the
// test reads once the schedule has settled: asleep on the test clock, or done with the refresh.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillScheduleCompactionTests {
    @Test func theOpenAppCompactsTheHistoryOnceAfterItsFirstFill() async throws {
        try await withTestContainer {
            let clock = TestClock()
            Container.historyBackfillClock.register { AnyClock(clock) }
            let log = Mutex<[String]>([])
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in
                DeferredTask {
                    log.withLock { $0.append("fill") }
                    return WeatherFillResult.filled(hours: 1)
                }
                .eraseToAnyUnitOfWork()
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).compact(now: .any).willProduce { _ in
                DeferredTask {
                    log.withLock { $0.append("compact") }
                    return PressureHistoryCompaction.unchanged
                }
                .eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { weatherFill }
            Container.pressureHistoryStore.register { historyStore }
            Container.backgroundTaskScheduler.register { MockBackgroundTaskScheduler() }
            Container.weatherFillSchedule.useProduction()
            let expectedFirst = ["fill", "compact"]
            let expectedSecond = ["fill", "compact", "fill"]

            let sut = Container.weatherFillSchedule()
            let filling = Task { await sut.fillWhileActive() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            let actualFirst = log.withLock { $0 }
            await clock.advance(by: .seconds(15 * 60))
            try await wait(until: log.withLock { $0.count } == 3, timeout: .seconds(5))
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            let actualSecond = log.withLock { $0 }
            filling.cancel()
            await filling.value

            #expect(actualFirst == expectedFirst)
            #expect(actualSecond == expectedSecond)
            verify(historyStore).compact(now: .any).called(.once)
        }
    }

    @Test func theOpenAppCompactsAfterAFirstFillThatFailed() async throws {
        try await withTestContainer {
            let clock = TestClock()
            Container.historyBackfillClock.register { AnyClock(clock) }
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in
                DeferredTask<WeatherFillResult> { throw CocoaError(.fileReadUnknown) }.eraseToAnyUnitOfWork()
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).compact(now: .any).willProduce { _ in
                DeferredTask { PressureHistoryCompaction.unchanged }.eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { weatherFill }
            Container.pressureHistoryStore.register { historyStore }
            Container.backgroundTaskScheduler.register { MockBackgroundTaskScheduler() }
            Container.weatherFillSchedule.useProduction()

            let sut = Container.weatherFillSchedule()
            let filling = Task { await sut.fillWhileActive() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            filling.cancel()
            await filling.value

            verify(historyStore).compact(now: .any).called(.once)
        }
    }

    // A compaction that fails is the history's own business: the fills go on.
    @Test func aCompactionThatFailsLeavesTheFillsGoing() async throws {
        try await withTestContainer {
            let clock = TestClock()
            Container.historyBackfillClock.register { AnyClock(clock) }
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in DeferredTask { WeatherFillResult.filled(hours: 1) }.eraseToAnyUnitOfWork() }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).compact(now: .any).willProduce { _ in
                DeferredTask<PressureHistoryCompaction> { throw PressureHistoryError.cannotSave }.eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { weatherFill }
            Container.pressureHistoryStore.register { historyStore }
            Container.backgroundTaskScheduler.register { MockBackgroundTaskScheduler() }
            Container.weatherFillSchedule.useProduction()

            let sut = Container.weatherFillSchedule()
            let filling = Task { await sut.fillWhileActive() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(15 * 60))
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            filling.cancel()
            await filling.value

            verify(weatherFill).fill(until: .any).called(2)
            verify(historyStore).compact(now: .any).called(.once)
        }
    }

    @Test func aBackgroundRefreshCompactsTheHistoryAfterItsFill() async throws {
        try await withTestContainer {
            let registered = SingleValueSubject<@Sendable (any BackgroundRefreshTask) -> Void>()
            let completed = SingleValueSubject<Bool>()
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).register(.any, handler: .any).willProduce { _, handler in
                try? registered.send(handler)
                return true
            }
            given(scheduler).submit(.any, after: .any).willReturn()
            let log = Mutex<[String]>([])
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in
                DeferredTask {
                    log.withLock { $0.append("fill") }
                    return WeatherFillResult.filled(hours: 3)
                }
                .eraseToAnyUnitOfWork()
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).compact(now: .any).willProduce { _ in
                DeferredTask {
                    log.withLock { $0.append("compact") }
                    return PressureHistoryCompaction.unchanged
                }
                .eraseToAnyUnitOfWork()
            }
            Container.backgroundTaskScheduler.register { scheduler }
            Container.weatherFill.register { weatherFill }
            Container.pressureHistoryStore.register { historyStore }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.weatherFillSchedule.useProduction()
            let task = MockBackgroundRefreshTask()
            given(task).setExpirationHandler(.any).willReturn()
            given(task).setTaskCompleted(success: .any).willProduce { success in try? completed.send(success) }
            let sut = Container.weatherFillSchedule()
            sut.registerBackgroundFill(
                identifier: "io.github.example.weatherfill",
                beforeFill: { DeferredTask {}.eraseToAnyUnitOfWork() },
                afterFill: { DeferredTask {}.eraseToAnyUnitOfWork() }
            )
            let refresh = try await registered.execute()
            let expected = ["fill", "compact"]

            refresh(task)

            let succeeded = try await completed.execute()
            let actual = log.withLock { $0 }
            #expect(succeeded)
            #expect(actual == expected)
        }
    }

    // The fill waits on a gate nothing opens; only the expiration ends it, and the refresh then
    // ends without compacting.
    @Test func aRefreshWhoseTimeRanOutDoesNotCompact() async throws {
        try await withTestContainer {
            let registered = SingleValueSubject<@Sendable (any BackgroundRefreshTask) -> Void>()
            let expiring = SingleValueSubject<@Sendable () -> Void>()
            let started = SingleValueSubject<Void>()
            let neverAnswered = SingleValueSubject<WeatherFillResult>()
            let completed = SingleValueSubject<Bool>()
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).register(.any, handler: .any).willProduce { _, handler in
                try? registered.send(handler)
                return true
            }
            given(scheduler).submit(.any, after: .any).willReturn()
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in
                DeferredTask {
                    try? started.send()
                    return try await neverAnswered.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            // Stubbed, so a call the schedule shouldn't make fails the verify below rather than
            // stopping the test at an unstubbed mock.
            let historyStore = MockPressureHistoryStore()
            given(historyStore).compact(now: .any).willProduce { _ in
                DeferredTask { PressureHistoryCompaction.unchanged }.eraseToAnyUnitOfWork()
            }
            Container.backgroundTaskScheduler.register { scheduler }
            Container.weatherFill.register { weatherFill }
            Container.pressureHistoryStore.register { historyStore }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.weatherFillSchedule.useProduction()
            let task = MockBackgroundRefreshTask()
            given(task).setExpirationHandler(.any).willProduce { handler in try? expiring.send(handler) }
            given(task).setTaskCompleted(success: .any).willProduce { success in try? completed.send(success) }
            let sut = Container.weatherFillSchedule()
            sut.registerBackgroundFill(
                identifier: "io.github.example.weatherfill",
                beforeFill: { DeferredTask {}.eraseToAnyUnitOfWork() },
                afterFill: { DeferredTask {}.eraseToAnyUnitOfWork() }
            )
            let refresh = try await registered.execute()
            refresh(task)
            let expire = try await expiring.execute()
            try await started.execute()

            expire()

            let succeeded = try await completed.execute()
            #expect(!succeeded)
            verify(historyStore).compact(now: .any).called(.never)
        }
    }

    // The fill succeeds; the compaction after it waits on a gate nothing opens, and the time runs
    // out while it does. The refresh didn't finish, so the system hears it failed.
    @Test func aRefreshWhoseTimeRanOutWhileCompactingReportsFailure() async throws {
        try await withTestContainer {
            let registered = SingleValueSubject<@Sendable (any BackgroundRefreshTask) -> Void>()
            let expiring = SingleValueSubject<@Sendable () -> Void>()
            let compacting = SingleValueSubject<Void>()
            let neverAnswered = SingleValueSubject<PressureHistoryCompaction>()
            let completed = SingleValueSubject<Bool>()
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).register(.any, handler: .any).willProduce { _, handler in
                try? registered.send(handler)
                return true
            }
            given(scheduler).submit(.any, after: .any).willReturn()
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in DeferredTask { WeatherFillResult.filled(hours: 3) }.eraseToAnyUnitOfWork() }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).compact(now: .any).willProduce { _ in
                DeferredTask {
                    try? compacting.send()
                    return try await neverAnswered.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.backgroundTaskScheduler.register { scheduler }
            Container.weatherFill.register { weatherFill }
            Container.pressureHistoryStore.register { historyStore }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.weatherFillSchedule.useProduction()
            let task = MockBackgroundRefreshTask()
            given(task).setExpirationHandler(.any).willProduce { handler in try? expiring.send(handler) }
            given(task).setTaskCompleted(success: .any).willProduce { success in try? completed.send(success) }
            let sut = Container.weatherFillSchedule()
            sut.registerBackgroundFill(
                identifier: "io.github.example.weatherfill",
                beforeFill: { DeferredTask {}.eraseToAnyUnitOfWork() },
                afterFill: { DeferredTask {}.eraseToAnyUnitOfWork() }
            )
            let refresh = try await registered.execute()
            refresh(task)
            let expire = try await expiring.execute()
            try await compacting.execute()

            expire()

            let succeeded = try await completed.execute()
            #expect(!succeeded)
            verify(task).setTaskCompleted(success: .any).called(.once)
        }
    }

    // The fill and the compaction both run up to the moment they start, so each is given a time
    // between one read just before the open app starts and one read once it sleeps.
    @Test func theOpenAppFillsAndCompactsUpToTheTimeItRuns() async throws {
        try await withTestContainer {
            let clock = TestClock()
            Container.historyBackfillClock.register { AnyClock(clock) }
            let fillTimes = Mutex<[Date]>([])
            let compactTimes = Mutex<[Date]>([])
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { until in
                fillTimes.withLock { $0.append(until) }
                return DeferredTask { WeatherFillResult.filled(hours: 1) }.eraseToAnyUnitOfWork()
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).compact(now: .any).willProduce { now in
                compactTimes.withLock { $0.append(now) }
                return DeferredTask { PressureHistoryCompaction.unchanged }.eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { weatherFill }
            Container.pressureHistoryStore.register { historyStore }
            Container.backgroundTaskScheduler.register { MockBackgroundTaskScheduler() }
            Container.weatherFillSchedule.useProduction()
            // One of each, at a time between the two read around the run.
            let expected = [true]

            let before = Date()
            let sut = Container.weatherFillSchedule()
            let filling = Task { await sut.fillWhileActive() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            let after = Date()
            filling.cancel()
            await filling.value

            let actualFills = fillTimes.withLock { $0 }.map { before <= $0 && $0 <= after }
            let actualCompactions = compactTimes.withLock { $0 }.map { before <= $0 && $0 <= after }
            #expect(actualFills == expected)
            #expect(actualCompactions == expected)
        }
    }

    @Test func aBackgroundRefreshFillsAndCompactsUpToTheTimeItRuns() async throws {
        try await withTestContainer {
            let registered = SingleValueSubject<@Sendable (any BackgroundRefreshTask) -> Void>()
            let completed = SingleValueSubject<Bool>()
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).register(.any, handler: .any).willProduce { _, handler in
                try? registered.send(handler)
                return true
            }
            given(scheduler).submit(.any, after: .any).willReturn()
            let fillTimes = Mutex<[Date]>([])
            let compactTimes = Mutex<[Date]>([])
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { until in
                fillTimes.withLock { $0.append(until) }
                return DeferredTask { WeatherFillResult.filled(hours: 3) }.eraseToAnyUnitOfWork()
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).compact(now: .any).willProduce { now in
                compactTimes.withLock { $0.append(now) }
                return DeferredTask { PressureHistoryCompaction.unchanged }.eraseToAnyUnitOfWork()
            }
            Container.backgroundTaskScheduler.register { scheduler }
            Container.weatherFill.register { weatherFill }
            Container.pressureHistoryStore.register { historyStore }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.weatherFillSchedule.useProduction()
            let task = MockBackgroundRefreshTask()
            given(task).setExpirationHandler(.any).willReturn()
            given(task).setTaskCompleted(success: .any).willProduce { success in try? completed.send(success) }
            let sut = Container.weatherFillSchedule()
            sut.registerBackgroundFill(
                identifier: "io.github.example.weatherfill",
                beforeFill: { DeferredTask {}.eraseToAnyUnitOfWork() },
                afterFill: { DeferredTask {}.eraseToAnyUnitOfWork() }
            )
            let refresh = try await registered.execute()
            // One of each, at a time between the two read around the run.
            let expected = [true]

            let before = Date()
            refresh(task)
            _ = try await completed.execute()
            let after = Date()

            let actualFills = fillTimes.withLock { $0 }.map { before <= $0 && $0 <= after }
            let actualCompactions = compactTimes.withLock { $0 }.map { before <= $0 && $0 <= after }
            #expect(actualFills == expected)
            #expect(actualCompactions == expected)
        }
    }
}
