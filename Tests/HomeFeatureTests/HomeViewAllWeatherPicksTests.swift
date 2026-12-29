import Afluent
import AirQualityHistory
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
import LocalNotificationsModule
import LocationService
import MigraineLog
import MigraineLogging
import MigraineRiskService
import Mockable
import OptionalFeatures
import PressureHistory
import PressureTimelineModule
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HomeFeature

// Taps on the tiles of the key under Home's chart of all the weather: hourly weather from 9:52 AM to
// 3:52 PM on December 15, 2026, UTC, then the forecast from 4:00 PM. The reads end on the serial executor,
// so megaYield is enough for them.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewAllWeatherPicksTests {
    @Test func tapsInTheKeyBringSeriesForwardTogetherAndASecondOnEachTakesItOut() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (0 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour), unit: .fahrenheit), relativeHumidity: 50 + Double(hour)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour))
                    )
                }
                let fourPM = Date(timeIntervalSince1970: 1_797_350_400)
                let forecast = WeatherForecast(readings: (0 ..< 24).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_008 - Double(hour) / 2, unit: UnitPressure.hectopascals),
                        timestamp: fourPM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit), relativeHumidity: 67
                        )
                    )
                })
                let airForecast = (0 ..< 24).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: fourPM.addingTimeInterval(Double(hour) * 3_600), airQuality: AirQuality(usAirQualityIndex: 40 + Double(hour))
                    )
                }
                // Last night's 7 hours 30 minutes, and a heart rate variability of 48 ms this morning.
                let samples = HealthSamples([
                    .sleep: [HealthSample(
                        start: Date(timeIntervalSince1970: 1_797_289_200), end: Date(timeIntervalSince1970: 1_797_316_200), value: 1
                    )],
                    .heartRateVariability: [HealthSample(
                        start: Date(timeIntervalSince1970: 1_797_310_800), end: Date(timeIntervalSince1970: 1_797_310_860), value: 48
                    )]
                ])
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { weather }.eraseToAnyUnitOfWork() }
                given(historyStore).entries(in: .any).willProduce { interval in
                    DeferredTask {
                        weather.filter { interval.contains($0.timestamp) }.map(PressureHistoryEntry.reading)
                    }
                    .eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                Container.weatherForecastService.register { forecastService }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { airForecast }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).readings().willReturn(PressureReadings { $0.finish(throwing: .unavailable) })
                Container.barometerService.register { barometerService }
                Container.locationService.register { MockLocationService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask { [MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_200))] }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in
                    DeferredTask { samples }.eraseToAnyUnitOfWork()
                }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherPicksTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let calendar = Calendar(identifier: .gregorian)
                let utc = try #require(TimeZone(identifier: "UTC"))
                let temperature = OverlaidSeries.weather(.temperature)
                let sleep = OverlaidSeries.health(.sleep)
                let expected: [Set<OverlaidSeries>] = [[], [temperature], [temperature, sleep], [sleep], []]

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var actualChart: [Set<OverlaidSeries>] = []
                var actualTiles: [[String]] = []
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    for key in ["temperatureKey", "sleepKey", "temperatureKey", "sleepKey", nil] {
                        try await sut.inspection.inspect { view in
                            actualChart.append(try view.find(OverlaidChart.self).actualView().forward)
                            actualTiles.append(try ["pressureKey", "temperatureKey", "humidityKey", "airQualityKey", "sleepKey"].filter {
                                try view.find(viewWithAccessibilityIdentifier: $0).accessibilityTraits().contains(.isSelected)
                            })
                            if let key { try view.find(viewWithAccessibilityIdentifier: key).button().tap() }
                        }
                    }
                }

                #expect(actualChart == expected)
                #expect(actualTiles == [[], ["temperatureKey"], ["temperatureKey", "sleepKey"], ["sleepKey"], []])
            }
        }
    }

    @Test func aFingerShowsItsMomentsValuesAndLeavesThePicksAsTheyAre() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (0 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour), unit: .fahrenheit), relativeHumidity: 50 + Double(hour)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour))
                    )
                }
                let fourPM = Date(timeIntervalSince1970: 1_797_350_400)
                let forecast = WeatherForecast(readings: (0 ..< 24).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_008 - Double(hour) / 2, unit: UnitPressure.hectopascals),
                        timestamp: fourPM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit), relativeHumidity: 67
                        )
                    )
                })
                let airForecast = (0 ..< 24).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: fourPM.addingTimeInterval(Double(hour) * 3_600), airQuality: AirQuality(usAirQualityIndex: 40 + Double(hour))
                    )
                }
                // Last night's 7 hours 30 minutes, and a heart rate variability of 48 ms this morning.
                let samples = HealthSamples([
                    .sleep: [HealthSample(
                        start: Date(timeIntervalSince1970: 1_797_289_200), end: Date(timeIntervalSince1970: 1_797_316_200), value: 1
                    )],
                    .heartRateVariability: [HealthSample(
                        start: Date(timeIntervalSince1970: 1_797_310_800), end: Date(timeIntervalSince1970: 1_797_310_860), value: 48
                    )]
                ])
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { weather }.eraseToAnyUnitOfWork() }
                given(historyStore).entries(in: .any).willProduce { interval in
                    DeferredTask {
                        weather.filter { interval.contains($0.timestamp) }.map(PressureHistoryEntry.reading)
                    }
                    .eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                Container.weatherForecastService.register { forecastService }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { airForecast }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).readings().willReturn(PressureReadings { $0.finish(throwing: .unavailable) })
                Container.barometerService.register { barometerService }
                Container.locationService.register { MockLocationService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask { [MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_200))] }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in
                    DeferredTask { samples }.eraseToAnyUnitOfWork()
                }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherPicksTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let calendar = Calendar(identifier: .gregorian)
                let utc = try #require(TimeZone(identifier: "UTC"))
                let picks: Set<OverlaidSeries> = [.weather(.temperature), .weather(.humidity)]

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var scrubbed: [String] = []
                var actualTime = ""
                var lifted: [String] = []
                var actualForward: [Set<OverlaidSeries>] = []
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    for key in ["temperatureKey", "humidityKey"] {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: key).button().tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(OverlaidChart.self).actualView().selection.wrappedValue = now.addingTimeInterval(-3 * 3_600)
                    }
                    try await sut.inspection.inspect { view in
                        scrubbed = try view.find(HomeWeatherKey.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actualTime = try view.find(viewWithAccessibilityIdentifier: "momentTime").text().string()
                        let chart = try view.find(OverlaidChart.self).actualView()
                        actualForward.append(chart.forward)
                        chart.selection.wrappedValue = nil
                    }
                    try await sut.inspection.inspect { view in
                        lifted = try view.find(HomeWeatherKey.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actualForward.append(try view.find(OverlaidChart.self).actualView().forward)
                    }
                }

                #expect(scrubbed == ["1012", "63°F", "53%", "AQI 33", "7h\u{00A0}30m", "48\u{00A0}ms"])
                #expect(actualTime == "Dec 15, 12:00 – 1:00 PM")
                #expect(lifted == ["1009", "60°F", "50%", "AQI 30", "7h\u{00A0}30m", "48\u{00A0}ms"])
                #expect(actualForward == [picks, picks])
            }
        }
    }

    @Test func voiceOverHearsEachTilesNameValueAndWhetherItIsPicked() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (0 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour), unit: .fahrenheit), relativeHumidity: 50 + Double(hour)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour))
                    )
                }
                let fourPM = Date(timeIntervalSince1970: 1_797_350_400)
                let forecast = WeatherForecast(readings: (0 ..< 24).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_008 - Double(hour) / 2, unit: UnitPressure.hectopascals),
                        timestamp: fourPM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit), relativeHumidity: 67
                        )
                    )
                })
                let airForecast = (0 ..< 24).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: fourPM.addingTimeInterval(Double(hour) * 3_600), airQuality: AirQuality(usAirQualityIndex: 40 + Double(hour))
                    )
                }
                // Last night's 7 hours 30 minutes, and a heart rate variability of 48 ms this morning.
                let samples = HealthSamples([
                    .sleep: [HealthSample(
                        start: Date(timeIntervalSince1970: 1_797_289_200), end: Date(timeIntervalSince1970: 1_797_316_200), value: 1
                    )],
                    .heartRateVariability: [HealthSample(
                        start: Date(timeIntervalSince1970: 1_797_310_800), end: Date(timeIntervalSince1970: 1_797_310_860), value: 48
                    )]
                ])
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { weather }.eraseToAnyUnitOfWork() }
                given(historyStore).entries(in: .any).willProduce { interval in
                    DeferredTask {
                        weather.filter { interval.contains($0.timestamp) }.map(PressureHistoryEntry.reading)
                    }
                    .eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                Container.weatherForecastService.register { forecastService }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { airForecast }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).readings().willReturn(PressureReadings { $0.finish(throwing: .unavailable) })
                Container.barometerService.register { barometerService }
                Container.locationService.register { MockLocationService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask { [MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_200))] }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in
                    DeferredTask { samples }.eraseToAnyUnitOfWork()
                }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherPicksTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let calendar = Calendar(identifier: .gregorian)
                let utc = try #require(TimeZone(identifier: "UTC"))
                let keys = ["pressureKey", "temperatureKey", "humidityKey", "airQualityKey", "sleepKey", "heartRateVariabilityKey"]

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var actualNames: [String] = []
                var actualValues: [String] = []
                var actualPicked: [Bool] = []
                var actualHints: [String] = []
                var areButtons = false
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    for key in ["temperatureKey", "humidityKey"] {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: key).button().tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(OverlaidChart.self).actualView().selection.wrappedValue = now.addingTimeInterval(-3 * 3_600)
                    }
                    try await sut.inspection.inspect { view in
                        let tiles = try keys.map { try view.find(viewWithAccessibilityIdentifier: $0) }
                        actualNames = try tiles.map { try $0.accessibilityLabel().string() }
                        actualValues = try tiles.map { try $0.accessibilityValue().string() }
                        actualPicked = try tiles.map { try $0.accessibilityTraits().contains(.isSelected) }
                        actualHints = try tiles.map { try $0.accessibilityHint().string() }
                        areButtons = try tiles.allSatisfy { try $0.accessibilityTraits().contains(.isButton) }
                    }
                }

                #expect(actualNames == ["Pressure", "Temperature", "Humidity", "Air quality", "Sleep", "Heart rate variability"])
                #expect(actualValues == [
                    "Weather sea-level pressure 1012 hectopascals.", "Temperature 63 degrees Fahrenheit.", "Relative humidity 53 percent.",
                    "US Air Quality Index 33, good.", "Sleep 7 hours 30 minutes, night to December 15.",
                    "Heart rate variability 48 milliseconds, December 15."
                ])
                #expect(actualPicked == [false, true, true, false, false, false])
                let brings = "Brings it forward on the chart"
                let takes = "Takes it out of those brought forward"
                #expect(actualHints == [brings, takes, takes, brings, brings, brings])
                #expect(areButtons)
            }
        }
    }
}
