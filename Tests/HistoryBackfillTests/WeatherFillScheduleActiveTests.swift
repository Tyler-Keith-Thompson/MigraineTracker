import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import Mockable
import Testing
@testable import HistoryBackfill

// Fills while the app is open, on a test clock: the test waits until the loop sleeps on it
// (`checkSuspension()` throws while something sleeps, and `wait` polls on the real clock), then
// advances it.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillScheduleActiveTests {
    @Test func theOpenAppFillsAtOnceAndAgainFifteenMinutesLater() async throws {
        try await withTestContainer {
            let clock = TestClock()
            Container.historyBackfillClock.register { AnyClock(clock) }
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in DeferredTask { WeatherFillResult.filled(hours: 1) }.eraseToAnyUnitOfWork() }
            Container.weatherFill.register { weatherFill }
            Container.backgroundTaskScheduler.register { MockBackgroundTaskScheduler() }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let sut = Container.weatherFillSchedule()
            let filling = Task { await sut.fillWhileActive() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            verify(weatherFill).fill(until: .any).called(.once)
            await clock.advance(by: .seconds(15 * 60 - 1))
            verify(weatherFill).fill(until: .any).called(.once)

            await clock.advance(by: .seconds(1))

            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            verify(weatherFill).fill(until: .any).called(2)
            filling.cancel()
            await filling.value
        }
    }

    @Test func aFillThatKnewNoLocationIsTriedAgainAfterAMinute() async throws {
        try await withTestContainer {
            let clock = TestClock()
            Container.historyBackfillClock.register { AnyClock(clock) }
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in DeferredTask { WeatherFillResult.noLocation }.eraseToAnyUnitOfWork() }
            Container.weatherFill.register { weatherFill }
            Container.backgroundTaskScheduler.register { MockBackgroundTaskScheduler() }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let sut = Container.weatherFillSchedule()
            let filling = Task { await sut.fillWhileActive() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(59))
            verify(weatherFill).fill(until: .any).called(.once)

            await clock.advance(by: .seconds(1))

            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            verify(weatherFill).fill(until: .any).called(2)
            filling.cancel()
            await filling.value
        }
    }

    @Test func aFillThatFailsIsTriedAgainFifteenMinutesLater() async throws {
        try await withTestContainer {
            let clock = TestClock()
            Container.historyBackfillClock.register { AnyClock(clock) }
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in
                DeferredTask<WeatherFillResult> { throw CocoaError(.fileReadUnknown) }.eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { weatherFill }
            Container.backgroundTaskScheduler.register { MockBackgroundTaskScheduler() }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let sut = Container.weatherFillSchedule()
            let filling = Task { await sut.fillWhileActive() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(15 * 60 - 1))
            verify(weatherFill).fill(until: .any).called(.once)

            await clock.advance(by: .seconds(1))

            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            verify(weatherFill).fill(until: .any).called(2)
            filling.cancel()
            await filling.value
        }
    }

    @Test func leavingTheForegroundEndsTheFillsWhileWaiting() async throws {
        try await withTestContainer {
            let clock = TestClock()
            Container.historyBackfillClock.register { AnyClock(clock) }
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in DeferredTask { WeatherFillResult.filled(hours: 0) }.eraseToAnyUnitOfWork() }
            Container.weatherFill.register { weatherFill }
            Container.backgroundTaskScheduler.register { MockBackgroundTaskScheduler() }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let sut = Container.weatherFillSchedule()
            let filling = Task { await sut.fillWhileActive() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))

            filling.cancel()

            await filling.value
            await clock.run()
            verify(weatherFill).fill(until: .any).called(.once)
        }
    }

    // The fill waits on a gate nothing opens; cancelling ends it, and the loop with it.
    @Test func leavingTheForegroundDuringAFillEndsTheFillsWithoutAnother() async throws {
        try await withTestContainer {
            let clock = TestClock()
            Container.historyBackfillClock.register { AnyClock(clock) }
            let started = SingleValueSubject<Void>()
            let neverAnswered = SingleValueSubject<WeatherFillResult>()
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in
                DeferredTask {
                    try? started.send()
                    return try await neverAnswered.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { weatherFill }
            Container.backgroundTaskScheduler.register { MockBackgroundTaskScheduler() }
            Container.pressureHistoryStore.useProduction()
            Container.weatherFillSchedule.useProduction()
            let sut = Container.weatherFillSchedule()
            let filling = Task { await sut.fillWhileActive() }
            try await started.execute()

            filling.cancel()

            await filling.value
            verify(weatherFill).fill(until: .any).called(.once)
        }
    }
}
