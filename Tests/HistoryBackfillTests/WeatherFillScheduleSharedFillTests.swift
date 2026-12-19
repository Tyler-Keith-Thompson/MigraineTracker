import Afluent
import AirQualityHistory
import AfluentTesting
import BarometerService
import Clocks
import DependencyInjection
import Foundation
import LocationService
import Mockable
import PressureHistory
import Testing
import WeatherHistory
@testable import HistoryBackfill

// The open app's loop and a background refresh sharing one run of the real fill, which a mock
// passes on to so the test knows when each has asked for it. The weather source's first answer
// waits on a gate nothing opens; the refresh's expiry cancels the run.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillScheduleSharedFillTests {
    @Test func aBackgroundRefreshWhoseTimeRunsOutWhileTheOpenAppSharesItsFillLeavesTheAppFilling() async throws {
        try await withTestContainer {
            let clock = TestClock()
            Container.historyBackfillClock.register { AnyClock(clock) }
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let asked = SingleValueSubject<Void>()
            let neverAnswered = SingleValueSubject<[PressureReading]>()
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory)
                .hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                    DeferredTask {
                        try? asked.send()
                        return try await neverAnswered.execute()
                    }
                    .eraseToAnyUnitOfWork()
                }
                .hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                    DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork()
                }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            let fill = _WeatherFill()
            let refreshAsked = SingleValueSubject<Void>()
            let appAsked = SingleValueSubject<Void>()
            let weatherFill = MockWeatherFill()
            given(weatherFill)
                .fill(until: .any).willProduce { now in
                    let work = fill.fill(until: now)
                    try? refreshAsked.send()
                    return work
                }
                .fill(until: .any).willProduce { now in
                    let work = fill.fill(until: now)
                    try? appAsked.send()
                    return work
                }
                .fill(until: .any).willProduce { now in fill.fill(until: now) }
            Container.weatherFill.register { weatherFill }
            let registered = SingleValueSubject<@Sendable (any BackgroundRefreshTask) -> Void>()
            let expiring = SingleValueSubject<@Sendable () -> Void>()
            let completed = SingleValueSubject<Bool>()
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).register(.any, handler: .any).willProduce { _, handler in
                try? registered.send(handler)
                return true
            }
            given(scheduler).submit(.any, after: .any).willReturn()
            Container.backgroundTaskScheduler.register { scheduler }
            let task = MockBackgroundRefreshTask()
            given(task).setExpirationHandler(.any).willProduce { handler in try? expiring.send(handler) }
            given(task).setTaskCompleted(success: .any).willProduce { success in try? completed.send(success) }
            Container.weatherFillSchedule.useProduction()
            let sut = Container.weatherFillSchedule()
            sut.registerBackgroundFill(
                identifier: "io.github.example.weatherfill",
                beforeFill: { DeferredTask {}.eraseToAnyUnitOfWork() },
                afterFill: { DeferredTask {}.eraseToAnyUnitOfWork() }
            )
            let refresh = try await registered.execute()
            refresh(task)
            let expire = try await expiring.execute()
            try await refreshAsked.execute()
            try await asked.execute()
            let filling = Task { await sut.fillWhileActive() }
            try await appAsked.execute()
            expire()
            _ = try await completed.execute()
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))

            await clock.advance(by: .seconds(15 * 60))

            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(2)
            filling.cancel()
            await filling.value
        }
    }
}
