import Afluent
import Clocks
import DependencyInjection
import Foundation
import Mockable
import Testing
@testable import HistoryBackfill

// Background refresh through a mocked scheduler: the test plays the system, calling the handler the
// schedule registered with a mocked task, and the task's expiration handler when time runs out.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillScheduleBackgroundTests {
    @Test func registeringAsksForTheFirstBackgroundRefreshAnHourOnForTheIdentifierGiven() async throws {
        withTestContainer {
            let identifier = "io.github.example.weatherfill"
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).register(.any, handler: .any).willReturn(true)
            given(scheduler).submit(.any, after: .any).willReturn()
            Container.backgroundTaskScheduler.register { scheduler }
            Container.weatherFill.register { MockWeatherFill() }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let sut = Container.weatherFillSchedule()

            sut.registerBackgroundFill(identifier: identifier)

            verify(scheduler).register(.value(identifier), handler: .any).called(.once)
            verify(scheduler).submit(.value(identifier), after: .value(.seconds(3_600))).called(.once)
        }
    }

    @Test func aRegistrationTheSystemRefusesAsksForNoRefresh() async throws {
        withTestContainer {
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).register(.any, handler: .any).willReturn(false)
            Container.backgroundTaskScheduler.register { scheduler }
            Container.weatherFill.register { MockWeatherFill() }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let sut = Container.weatherFillSchedule()

            sut.registerBackgroundFill(identifier: "io.github.example.weatherfill")

            verify(scheduler).submit(.any, after: .any).called(.never)
        }
    }

    @Test func aBackgroundRefreshAsksForTheNextFillsAndTellsTheSystemItSucceeded() async throws {
        try await withTestContainer {
            let identifier = "io.github.example.weatherfill"
            let registered = SingleValueSubject<@Sendable (any BackgroundRefreshTask) -> Void>()
            let completed = SingleValueSubject<Bool>()
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).register(.any, handler: .any).willProduce { _, handler in
                try? registered.send(handler)
                return true
            }
            given(scheduler).submit(.any, after: .any).willReturn()
            Container.backgroundTaskScheduler.register { scheduler }
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in DeferredTask { WeatherFillResult.filled(hours: 3) }.eraseToAnyUnitOfWork() }
            Container.weatherFill.register { weatherFill }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let task = MockBackgroundRefreshTask()
            given(task).setExpirationHandler(.any).willReturn()
            given(task).setTaskCompleted(success: .any).willProduce { success in try? completed.send(success) }
            let sut = Container.weatherFillSchedule()
            sut.registerBackgroundFill(identifier: identifier)
            let refresh = try await registered.execute()

            refresh(task)

            let actual = try await completed.execute()
            #expect(actual)
            verify(weatherFill).fill(until: .any).called(.once)
            verify(scheduler).submit(.value(identifier), after: .value(.seconds(3_600))).called(2)
        }
    }

    @Test func aBackgroundRefreshWhoseFillFailsTellsTheSystemItDidNotSucceed() async throws {
        try await withTestContainer {
            let registered = SingleValueSubject<@Sendable (any BackgroundRefreshTask) -> Void>()
            let completed = SingleValueSubject<Bool>()
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).register(.any, handler: .any).willProduce { _, handler in
                try? registered.send(handler)
                return true
            }
            given(scheduler).submit(.any, after: .any).willReturn()
            Container.backgroundTaskScheduler.register { scheduler }
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in
                DeferredTask<WeatherFillResult> { throw CocoaError(.fileReadUnknown) }.eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { weatherFill }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let task = MockBackgroundRefreshTask()
            given(task).setExpirationHandler(.any).willReturn()
            given(task).setTaskCompleted(success: .any).willProduce { success in try? completed.send(success) }
            let sut = Container.weatherFillSchedule()
            sut.registerBackgroundFill(identifier: "io.github.example.weatherfill")
            let refresh = try await registered.execute()

            refresh(task)

            let actual = try await completed.execute()
            #expect(!actual)
        }
    }

    // The fill waits on a gate nothing opens; only the expiration ends it.
    @Test func whenARefreshsTimeRunsOutTheFillIsCancelledAndTheSystemToldItDidNotSucceed() async throws {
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
            Container.backgroundTaskScheduler.register { scheduler }
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in
                DeferredTask {
                    try? started.send()
                    return try await neverAnswered.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { weatherFill }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let task = MockBackgroundRefreshTask()
            given(task).setExpirationHandler(.any).willProduce { handler in try? expiring.send(handler) }
            given(task).setTaskCompleted(success: .any).willProduce { success in try? completed.send(success) }
            let sut = Container.weatherFillSchedule()
            sut.registerBackgroundFill(identifier: "io.github.example.weatherfill")
            let refresh = try await registered.execute()
            refresh(task)
            let expire = try await expiring.execute()
            try await started.execute()

            expire()

            let actual = try await completed.execute()
            #expect(!actual)
            verify(task).setTaskCompleted(success: .any).called(.once)
        }
    }

    @Test func goingToTheBackgroundAsksForARefreshAnHourOn() async throws {
        withTestContainer {
            let identifier = "io.github.example.weatherfill"
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).submit(.any, after: .any).willReturn()
            Container.backgroundTaskScheduler.register { scheduler }
            Container.weatherFill.register { MockWeatherFill() }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let sut = Container.weatherFillSchedule()

            sut.scheduleBackgroundFill(identifier: identifier)

            verify(scheduler).submit(.value(identifier), after: .value(.seconds(3_600))).called(.once)
        }
    }

    @Test func aRefreshTheSystemWontScheduleIsLeftAtThat() async throws {
        withTestContainer {
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).submit(.any, after: .any).willThrow(BackgroundRefreshError.notScheduled)
            Container.backgroundTaskScheduler.register { scheduler }
            Container.weatherFill.register { MockWeatherFill() }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let sut = Container.weatherFillSchedule()

            sut.scheduleBackgroundFill(identifier: "io.github.example.weatherfill")

            verify(scheduler).submit(.any, after: .any).called(.once)
        }
    }
}
