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

// Hourly weather from 9:52 AM to 3:52 PM on December 15, 2026, UTC, then the forecast from 4:00 PM, and a
// migraine at 1:10 PM. The reads end on the serial executor, so megaYield is enough for them.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewAllWeatherTests {
    @Test func allWeatherTakesTheCurvesPlaceWithEverySeriesValueByEyeAndByVoiceOver() async throws {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherTests.\(UUID().uuidString)"))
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

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var actualValues: [String] = []
                var actualSpoken = ""
                var actualName = ""
                var actualForecasts = 0
                var showsCurve = true
                var actualMarks: [Date] = []
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self)
                        actualValues = try view.find(HomeWeatherKey.self).findAll(ViewType.Text.self).map { try $0.string() }
                        let element = try chart.find(viewWithAccessibilityIdentifier: "allWeatherChart")
                        actualSpoken = try element.accessibilityValue().string()
                        actualName = try element.accessibilityLabel().string()
                        actualForecasts = try chart.actualView().plot.weather.count { !$0.forecast.isEmpty }
                        actualMarks = try chart.actualView().marks.marked.map(\.start)
                        showsCurve = (try? view.find(PressureSparkline.self)) != nil
                    }
                }

                #expect(actualValues == ["1009", "60°F", "50%", "AQI 30", "7h\u{00A0}30m", "48\u{00A0}ms"])
                #expect(
                    actualSpoken == """
                    Latest: Weather sea-level pressure 1009 hectopascals. Temperature 60 degrees Fahrenheit. \
                    Relative humidity 50 percent. US Air Quality Index 30, good. Sleep 7 hours 30 minutes. \
                    Heart rate variability 48 milliseconds. Then the forecast. 1 migraine marked.
                    """
                )
                #expect(actualName == "All weather over time, past day")
                #expect(actualForecasts == 4)
                #expect(actualMarks == [Date(timeIntervalSince1970: 1_797_340_200)])
                #expect(!showsCurve)
            }
        }
    }

    @Test func aFingerShowsItsMomentsTimeAndValuesUntilItLifts() async throws {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherTests.\(UUID().uuidString)"))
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

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var scrubbed: [String] = []
                var actualTime = ""
                var actualSpoken = ""
                var forecastValues: [String] = []
                var lifted: [String] = []
                var showsTimeAfter = true
                var showsAdd = true
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    try await sut.inspection.inspect { view in
                        // 12:52 PM, in the hour of the forecast-free day three hours back.
                        try view.find(OverlaidChart.self).actualView().selection.wrappedValue = now.addingTimeInterval(-3 * 3_600)
                    }
                    try await sut.inspection.inspect { view in
                        scrubbed = try view.find(HomeWeatherKey.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actualTime = try view.find(viewWithAccessibilityIdentifier: "momentTime").text().string()
                        actualSpoken = try view.find(OverlaidChart.self).actualView().spoken
                        showsAdd = (try? view.find(button: "Add a migraine here")) != nil
                        try view.find(OverlaidChart.self).actualView().selection.wrappedValue = fourPM.addingTimeInterval(7_200)
                    }
                    try await sut.inspection.inspect { view in
                        forecastValues = try view.find(HomeWeatherKey.self).findAll(ViewType.Text.self).map { try $0.string() }
                        try view.find(OverlaidChart.self).actualView().selection.wrappedValue = nil
                    }
                    try await sut.inspection.inspect { view in
                        lifted = try view.find(HomeWeatherKey.self).findAll(ViewType.Text.self).map { try $0.string() }
                        showsTimeAfter = (try? view.find(viewWithAccessibilityIdentifier: "momentTime")) != nil
                    }
                }

                #expect(scrubbed == ["1012", "63°F", "53%", "AQI 33", "7h\u{00A0}30m", "48\u{00A0}ms"])
                #expect(actualTime == "Dec 15, 12:00 – 1:00 PM")
                // The times' own spaces are the system's to pick.
                #expect(
                    actualSpoken.hasSuffix("""
                    Weather sea-level pressure 1012 hectopascals. Temperature 63 degrees Fahrenheit. \
                    Relative humidity 53 percent. US Air Quality Index 33, good. \
                    Sleep 7 hours 30 minutes, night to December 15. \
                    Heart rate variability 48 milliseconds, December 15. No migraine started.
                    """)
                )
                #expect(!showsAdd)
                #expect(forecastValues == ["1007", "53°F", "67%", "AQI 42", "7h\u{00A0}30m", "48\u{00A0}ms"])
                #expect(lifted == ["1009", "60°F", "50%", "AQI 30", "7h\u{00A0}30m", "48\u{00A0}ms"])
                #expect(!showsTimeAfter)
            }
        }
    }

    @Test func aMomentLeavesWhatTheChartDrawsAsItWas() async throws {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherTests.\(UUID().uuidString)"))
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

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var before: (marks: PainMarks, content: OverlaidChartContent)?
                var after: (marks: PainMarks, content: OverlaidChartContent)?
                var actualSelected: Date?
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        before = (chart.marks, chart.content)
                        chart.scrub(.drag(now.addingTimeInterval(-3 * 3_600)))
                    }
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        after = (chart.marks, chart.content)
                        actualSelected = chart.selected?.interval.start
                    }
                }

                #expect(actualSelected != nil)
                #expect(before?.marks == after?.marks)
                #expect(before?.content == after?.content)
            }
        }
    }

    @Test func voiceOverStepsThroughTheMomentsAndGoesBackToNow() async throws {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherTests.\(UUID().uuidString)"))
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

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var stepped: String?
                var actualAction: String?
                var actionAtRest: String?
                var returned: PressureMoment?
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        actionAtRest = chart.action?.name
                        chart.adjust(.increment)
                    }
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        stepped = chart.spoken
                        actualAction = chart.action?.name
                        chart.action?.perform()
                    }
                    try await sut.inspection.inspect { view in
                        returned = try view.find(OverlaidChart.self).actualView().selected
                    }
                }

                #expect(actionAtRest == nil)
                #expect(stepped?.hasPrefix("December 15, 2026, 9:00") == true)
                #expect(actualAction == "Back to now")
                #expect(returned == nil)
            }
        }
    }

    @Test func withItOffHomeDrawsItsCurveAndReadsNothingMore() async throws {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherTests.\(UUID().uuidString)"))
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

                let sut = HomeView()
                var showsCurve = false
                var showsChart = true
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    try await sut.inspection.inspect { view in
                        showsCurve = (try? view.find(PressureSparkline.self)) != nil
                        showsChart = (try? view.find(HomeWeatherChart.self)) != nil
                    }
                }

                #expect(showsCurve)
                #expect(!showsChart)
                verify(historyStore).entries(in: .any).called(.never)
                verify(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).called(.never)
                verify(healthService).healthSamples(of: .any, in: .any).called(.never)
            }
        }
    }

    @Test func healthThatCannotBeReadLeavesTheWeatherAlone() async throws {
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
                    DeferredTask<HealthSamples> { throw HealthServiceError.cannotRead }.eraseToAnyUnitOfWork()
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherTests.\(UUID().uuidString)"))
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

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var actualSeries: [OverlaidSeries] = []
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    try await sut.inspection.inspect { view in
                        actualSeries = try view.find(HomeWeatherKey.self).actualView().entries.map(\.series)
                    }
                }

                #expect(actualSeries == [.weather(.pressure), .weather(.temperature), .weather(.humidity), .weather(.airQuality)])
            }
        }
    }

    @Test func anAirForecastThatCannotBeReadLeavesOnlyItsLineWithoutOne() async throws {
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
                    DeferredTask<[AirQualityReading]> { throw AirQualityHistoryError.transportFailed }.eraseToAnyUnitOfWork()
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherTests.\(UUID().uuidString)"))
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

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var withForecast: [WeatherSeries.Quantity] = []
                var actualCount = 0
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    try await sut.inspection.inspect { view in
                        withForecast = try view.find(OverlaidChart.self).actualView().plot.weather.filter { !$0.forecast.isEmpty }.map(\.quantity)
                        actualCount = try view.find(HomeWeatherKey.self).actualView().entries.count
                    }
                }

                #expect(withForecast == [.pressure, .temperature, .humidity])
                #expect(actualCount == 6)
            }
        }
    }

    @Test func aDayThatCannotBeReadLeavesTheCurve() async throws {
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
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask<[PressureHistoryEntry]> { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork()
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherTests.\(UUID().uuidString)"))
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

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var showsCurve = false
                var showsChart = true
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                    await Task.megaYield()
                    try await sut.inspection.inspect { view in
                        showsCurve = (try? view.find(PressureSparkline.self)) != nil
                        showsChart = (try? view.find(HomeWeatherChart.self)) != nil
                    }
                }

                #expect(showsCurve)
                #expect(!showsChart)
                verify(healthService).healthSamples(of: .any, in: .any).called(.never)
            }
        }
    }

    @Test func aScreenMadeAgainShowsTheDayAtOnceAndReadsItAgainOnlyOnceTheHistoryMoved() async throws {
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
                let revision = LockIsolated(0)
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willProduce { revision.value }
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewAllWeatherTests.\(UUID().uuidString)"))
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

                let sut = HomeView(optionalFeatures: [.allWeatherChart])
                var actualFirst: [Int] = []
                for next in [0, 0, 1] {
                    revision.setValue(next)
                    let again = next == 0 && actualFirst.isEmpty ? sut : HomeView(optionalFeatures: [.allWeatherChart])
                try await ViewHosting.host(
                    again
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, utc)
                ) {
                        // Before the screen's reads have run.
                        try await again.inspection.inspect { view in
                            actualFirst.append((try? view.find(HomeWeatherKey.self).actualView().entries.count) ?? 0)
                        }
                        await Task.megaYield()
                }
                }

                #expect(actualFirst == [0, 6, 6])
                verify(historyStore).entries(in: .any).called(.exactly(2))
                verify(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).called(.once)
                // Nothing says when Health changed, so it is read each time the screen appears.
                verify(healthService).healthSamples(of: .any, in: .any).called(.exactly(3))
            }
        }
    }
}
