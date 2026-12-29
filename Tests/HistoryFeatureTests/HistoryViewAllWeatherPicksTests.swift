import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import OptionalFeatures
import PressureHistory
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// The series picked in the key of all the weather, from one period to the next. The wall clock is a mock at
// Tuesday, December 15, 2026, 3:52 PM UTC. Hourly weather from 9:52 AM to 3:52 PM that day with no air
// quality, and three days before with some, so the week holds the air's line and the day doesn't; the
// weather's forecast from 3:00 PM and none of the air; and a migraine at 3:30 PM.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewAllWeatherPicksTests {
    @Test(arguments: [
        (picks: [.weather(.airQuality), .weather(.temperature)], day: [.weather(.temperature)]),
        (picks: [.weather(.airQuality)], day: [])
    ] as [(picks: [OverlaidSeries], day: Set<OverlaidSeries>)])
    func thePicksOutliveAPeriodWithNothingOfOne(picks: [OverlaidSeries], day: Set<OverlaidSeries>) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (Array(0 ... 6) + Array(72 ... 78)).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour), unit: .fahrenheit), relativeHumidity: 50 + Double(hour)
                        ),
                        airQuality: hour < 72 ? nil : AirQuality(usAirQualityIndex: 30 + Double(hour))
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit),
                            relativeHumidity: 67 + Double(hour % 4)
                        )
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [] }.eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                Container.barometerService.register { barometerService }
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                var actualForward: [Set<OverlaidSeries>] = []
                var actualSelected: [[Bool]] = []

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let temperature = try view.find(viewWithAccessibilityIdentifier: "temperatureKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard temperature.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    for pick in picks {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: pick.identifier).button().tap()
                        }
                    }
                    for period in [HistoryPeriod.week, .day, .week] {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: period)
                        }
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                guard try view.find(AllWeatherPanel.self).actualView().charts.period == period else {
                                    throw InspectionError.notSupported("Another period")
                                }
                            }) != nil,
                            timeout: .seconds(10)
                        )
                        try await sut.inspection.inspect { view in
                            actualForward.append(try view.find(OverlaidChart.self).actualView().forward)
                            actualSelected.append(try ["airQualityKey", "temperatureKey"].map {
                                try view.find(viewWithAccessibilityIdentifier: $0).accessibilityTraits().contains(.isSelected)
                            })
                        }
                    }
                }

                #expect(actualForward == [Set(picks), day, Set(picks)])
                #expect(actualSelected == [Set(picks), day, Set(picks)].map { forward in
                    [OverlaidSeries.weather(.airQuality), .weather(.temperature)].map(forward.contains)
                })
            }
        }
    }
}
