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

// The chart of all the weather, which the person tries from Settings. The pressure history and the log
// are the real ones, in memory; Health is a mock not asked yet. The wall clock is a mock at Tuesday,
// December 15, 2026, 3:52 PM UTC, and the screen writes times in UTC for en_US. Seven hours of the
// weather, one reading an hour from 9:52 AM to 3:52 PM at Denver's place: 1009 hPa, 60 °F, 50% and an
// index of 30 at 3:00 PM, each 1 higher for each hour before it; a migraine at 3:30 PM. The forecast
// holds every hour from 3:00 PM for four days: 1009 hPa and 55 °F at 3:00 PM, each 1 lower each hour
// on, and the humidity 67% and the air's index 45, each plus the hour's place in a run of four. The
// hour holding now is the past's, so the plot draws each from 4:00 PM.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewAllWeatherTests {
    // Off, as it is until the person turns it on: no chip for it, and the pressure's chart to start with.
    @Test func turnedOffHistoryHasNoChipForItAndOpensOnThePressure() async throws {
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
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
                let expectedChips: [HistorySeries] = [.pressure, .barometer, .temperature, .humidity, .airQuality]
                var actualChips: [HistorySeries] = []
                var actualSelection: HistorySeries?
                var actualPanels: Int?
                var actualPressurePanels: Int?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let picker = try view.find(HistorySeriesPicker.self).actualView()
                        actualChips = picker.offered
                        actualSelection = picker.selection
                        actualPanels = view.findAll(AllWeatherPanel.self).count
                        actualPressurePanels = view.findAll(PressureTimelinePanel.self).count
                    }
                }

                #expect(actualChips == expectedChips)
                #expect(actualSelection == .pressure)
                #expect(actualPanels == 0)
                #expect(actualPressurePanels == 1)
            }
        }
    }

    // Its chip comes first and is the one picked: one plot with the four lines over each other, from a
    // week ago to three days ahead, and a key with each one's newest value; the migraine is marked
    // on it, and VoiceOver hears the newest values from the plot and what each line holds from the key.
    // Another chip still draws its own chart.
    @Test func turnedOnHistoryOpensOnOnePlotOfTheFourLinesWithTheMigraineMarked() async throws {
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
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
                let expectedChips: [HistorySeries] = [.allWeather, .pressure, .barometer, .temperature, .humidity, .airQuality]
                let expectedTitles = ["Pressure", "Temperature", "Humidity", "Air quality"]
                let expectedLabels = ["1009 hPa", "60°F", "50%", "30, Good"]
                let expectedStart = now.addingTimeInterval(-7 * 86_400)
                let expectedEnd = now.addingTimeInterval(3 * 86_400)
                let expectedValues = [
                    "Latest 1009 hectopascals. From 1009 to 1015 hectopascals. "
                        + "Then the forecast, from 937 to 1008 hectopascals.",
                    "Latest 60 degrees Fahrenheit. From 60 to 66 degrees Fahrenheit. "
                        + "Then the forecast, from -17 to 54 degrees Fahrenheit.",
                    "Latest 50 percent. From 50 to 56 percent. Then the forecast, from 67 to 70 percent.",
                    "Latest 30, good. From 30 to 36, good. Then the forecast, from 45 to 48, good."
                ]
                let expectedChartValue = "Latest: Weather sea-level pressure 1009 hectopascals. Temperature 60 degrees Fahrenheit. "
                    + "Relative humidity 50 percent. US Air Quality Index 30, good. Then the forecast. 1 migraine marked."
                let expectedCaption = "Each line spans its low to high. Upright: migraines."
                let keys = ["pressureKey", "temperatureKey", "humidityKey", "airQualityKey"]
                var actualChips: [HistorySeries] = []
                var actualTitles: [String] = []
                var actualLabels: [String] = []
                var actualTime: String?
                var actualDomains: [ClosedRange<Date>] = []
                var actualDrawn: [OverlaidSeries] = []
                var actualValues: [String] = []
                var actualChartValue: String?
                var actualMarks: [Date] = []
                var actualCaption: Bool?
                var actualPanelsAfterAnotherChip: Int?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The air's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard air.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualChips = try view.find(HistorySeriesPicker.self).actualView().offered
                        let panel = try view.find(AllWeatherPanel.self)
                        let entries = try panel.find(SeriesKey.self).actualView().entries
                        actualTitles = entries.map(\.series.title)
                        actualLabels = entries.map(\.value)
                        actualTime = try panel.find(AllWeatherHeader.self).actualView().time
                        let charts = try panel.findAll(OverlaidChart.self).map { try $0.actualView() }
                        actualDomains = charts.map(\.span.domain)
                        actualDrawn = charts.flatMap(\.plot.drawn)
                        actualValues = try keys.map { try view.find(viewWithAccessibilityIdentifier: $0).accessibilityValue().string() }
                        actualChartValue = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                        actualMarks = try panel.actualView().marks.marked.map(\.start)
                        actualCaption = (try? view.find(text: expectedCaption)) != nil
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Humidity").tap()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(ConditionTimelinePanel.self)
                        actualPanelsAfterAnotherChip = view.findAll(AllWeatherPanel.self).count
                    }
                }

                #expect(actualChips == expectedChips)
                #expect(actualTitles == expectedTitles)
                #expect(actualLabels == expectedLabels)
                #expect(actualTime?.hasPrefix("Latest: Dec 15, 3:00") == true)
                #expect(actualDomains == [expectedStart ... expectedEnd])
                #expect(actualDrawn == [.weather(.pressure), .weather(.temperature), .weather(.humidity), .weather(.airQuality)])
                #expect(actualValues == expectedValues)
                #expect(actualChartValue == expectedChartValue)
                #expect(actualMarks == [Date(timeIntervalSince1970: 1_797_348_600)])
                #expect(actualCaption == true)
                #expect(actualPanelsAfterAnotherChip == 0)
            }
        }
    }

    // A finger at 1:20 PM selects 1:00 PM: the key shows that hour's values in the person's units, the
    // header its time, and the plot tells VoiceOver the time and all four.
    @Test(arguments: AllWeatherUnits.allCases) func aMomentHeldReadsEverySeriesValueInThePersonsUnits(units: AllWeatherUnits) async throws {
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(units.pressureUnit)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(units.temperatureUnit)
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
                let onePM = Date(timeIntervalSince1970: 1_797_339_600)
                let time = "December 15, 2026, 1:00\u{202F}–\u{202F}2:00\u{202F}PM."
                let pressure = "Weather sea-level pressure \(units.spokenPressure)."
                let temperature = "Temperature \(units.spokenTemperature)."
                let humidity = "Relative humidity 52 percent."
                let airQuality = "US Air Quality Index 32, good."
                let started = "No migraine started."
                let expectedLabels = [units.pressure, units.temperature, "52%", "32, Good"]
                let expectedKeyValues = [pressure, temperature, humidity, airQuality]
                let expectedChartValue = ([time] + expectedKeyValues + [started]).joined(separator: " ")
                let keys = ["pressureKey", "temperatureKey", "humidityKey", "airQualityKey"]
                var actualLabels: [String] = []
                var actualTime: String?
                var actualKeyValues: [String] = []
                var actualChartValue: String?
                var actualSelected: Date?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The air's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard air.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        chart.scrub(.drag(onePM.addingTimeInterval(1_200)))
                        chart.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualLabels = try view.find(SeriesKey.self).actualView().entries.map(\.value)
                        actualTime = try view.find(AllWeatherHeader.self).actualView().time
                        actualKeyValues = try keys.map { try view.find(viewWithAccessibilityIdentifier: $0).accessibilityValue().string() }
                        actualChartValue = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                    }
                    try await sut.inspection.inspect { view in
                        actualSelected = try view.find(OverlaidChart.self).actualView().selected?.interval.start
                    }
                }

                #expect(actualLabels == expectedLabels)
                // The time's own spaces are the formatter's, which its tests pin.
                #expect(actualChartValue?.filter { !$0.isWhitespace } == expectedChartValue.filter { !$0.isWhitespace })
                #expect(actualKeyValues == expectedKeyValues)
                #expect(actualTime?.hasPrefix("Dec 15, 1:00") == true)
                #expect(actualSelected == onePM)
            }
        }
    }

    // 6:00 PM is the forecast's: the header over the values says so, and each value for VoiceOver, and the
    // button that adds a migraine is there, in the past's words, but off.
    @Test func aMomentInTheForecastReadsEverySeriesAsTheForecastsAndItsAddIsOff() async throws {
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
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
                let keys = ["pressureKey", "temperatureKey", "humidityKey", "airQualityKey"]
                let expectedLabels = ["1006 hPa", "52°F", "70%", "48, Good"]
                let expectedPhrases = [
                    "Forecast sea-level pressure 1006 hectopascals.", "Forecast temperature 52 degrees Fahrenheit.",
                    "Forecast relative humidity 70 percent.", "Forecast US Air Quality Index 48, good."
                ]
                var actualLabels: [String] = []
                var actualTime: String?
                var actualKeyValues: [String] = []
                var actualChartValue: String?
                var actualCallouts: Int?
                var actualCalloutsScrubbing: Int?
                var actualClearButton: Bool?
                var actualWords: [String] = []
                var actualAddIsOff: Bool?
                var actualAddHint: String?
                var actualAddAction: Bool?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The air's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard air.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        chart.scrub(.drag(Date(timeIntervalSince1970: 1_797_357_600)))
                    }
                    try await sut.inspection.inspect { view in
                        actualCalloutsScrubbing = view.findAll(MomentCallout.self).count
                        try view.find(OverlaidChart.self).actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualLabels = try view.find(SeriesKey.self).actualView().entries.map(\.value)
                        actualTime = try view.find(AllWeatherHeader.self).actualView().time
                        actualKeyValues = try keys.map { try view.find(viewWithAccessibilityIdentifier: $0).accessibilityValue().string() }
                        let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart")
                        actualChartValue = try chart.accessibilityValue().string()
                        actualAddAction = (try? chart.accessibilityActions().find(button: "Add a migraine here")) != nil
                    }
                    try await sut.inspection.inspect { view in
                        actualCallouts = view.findAll(MomentCallout.self).count
                        let callout = try view.find(MomentCallout.self)
                        actualClearButton = (try? callout.find(viewWithAccessibilityIdentifier: "clearMoment")) != nil
                        actualWords = try callout.findAll(ViewType.Text.self).map { try $0.string() }
                        let add = try callout.find(AddAtMomentButton.self).find(ViewType.Button.self)
                        actualAddIsOff = add.isDisabled()
                        actualAddHint = try add.accessibilityHint().string()
                    }
                }

                #expect(actualLabels == expectedLabels)
                #expect(actualTime?.hasPrefix("Forecast: Dec 15, 6:00") == true)
                #expect(actualKeyValues == expectedPhrases)
                #expect(actualChartValue?.contains(expectedPhrases.joined(separator: " ")) == true)
                #expect(actualCalloutsScrubbing == 0)
                #expect(actualCallouts == 1)
                #expect(actualClearButton == true)
                #expect(actualWords == ["Add a migraine here"])
                #expect(actualAddIsOff == true)
                #expect(actualAddHint == "A migraine can't be added in the forecast")
                #expect(actualAddAction == false)
            }
        }
    }

    // No reading carries the air: its entry in the key says so and is off, the plot draws no line and no
    // symbol for it, never one at zero, and a moment says there is no reading of it.
    @Test func aSeriesWithNoDataSaysSoInTheKeyAndIsNotDrawn() async throws {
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
                        airQuality: nil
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
                let air = [AirQualityReading]()
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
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
                var actualWords: String?
                var actualIsOff: Bool?
                var actualDrawn: [OverlaidSeries] = []
                var actualEnds: Set<OverlaidSeries> = []
                var actualCrossings: Set<OverlaidSeries> = []
                var actualLabelAtRest: String?
                var actualLabels: [String] = []
                var actualValue: String?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The air's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let humidity = try view.find(viewWithAccessibilityIdentifier: "humidityKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard humidity.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let key = try view.find(viewWithAccessibilityIdentifier: "airQualityKey")
                        actualWords = try key.accessibilityValue().string()
                        actualIsOff = try key.button().isDisabled()
                        actualLabelAtRest = try view.find(SeriesKey.self).actualView().entries.last?.value
                        let plot = try view.find(OverlaidChart.self).actualView().plot
                        actualDrawn = plot.drawn
                        actualEnds = Set(plot.ends.keys)
                        actualCrossings = Set(plot.crossings(at: Date(timeIntervalSince1970: 1_797_339_600)).keys)
                    }
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        chart.scrub(.drag(Date(timeIntervalSince1970: 1_797_339_600)))
                        chart.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualLabels = try view.find(SeriesKey.self).actualView().entries.map(\.value)
                        actualValue = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                    }
                }

                let expectedDrawn: [OverlaidSeries] = [.weather(.pressure), .weather(.temperature), .weather(.humidity)]
                #expect(actualWords == "No air quality data for this period yet.")
                #expect(actualIsOff == true)
                #expect(actualDrawn == expectedDrawn)
                #expect(actualEnds == Set(expectedDrawn))
                #expect(actualCrossings == Set(expectedDrawn))
                #expect(actualLabelAtRest == "No data")
                #expect(actualLabels == ["1011 hPa", "62°F", "52%", "No data"])
                #expect(actualValue?.contains("US Air Quality Index, no reading.") == true)
            }
        }
    }

    // The callout, over the plot: with a finger down, only what started then, whose words let a drag through
    // to the plot and are hidden from VoiceOver, which hears them as the plot's value, and no callout where
    // nothing did; with that moment held, × and the add button alone, elements of their own.
    // The button, or VoiceOver's action on the plot, adds a migraine there, marked on the plot and said over
    // it, with Undo and Change time; × lets go of the moment.
    @Test(arguments: [false, true]) func aMigraineAddedFromAHeldMomentIsMarkedOnThePlot(byVoiceOver: Bool) async throws {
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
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
                let onePM = Date(timeIntervalSince1970: 1_797_339_600)
                let identifiers = ["clearMoment", "allReadings", "addMigraine"]
                var actualScrubbingButtons: [Bool] = []
                var actualHeldButtons: [Bool] = []
                var actualLabels: [String] = []
                var actualWordsTakeTouches: Bool?
                var actualWordsAreHidden: Bool?
                var actualCalloutsScrubbingNothing: Int?
                var actualHeldWords: Int?
                var actualChartHeld: String?
                var actualAddedButtons: [Bool] = []
                var actualMarks: [Date] = []
                var actualLoggedStarts: [Date] = []
                var actualSelectedAfterClear: Date?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The air's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard air.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        chart.scrub(.drag(Date(timeIntervalSince1970: 1_797_348_600)))
                    }
                    try await sut.inspection.inspect { view in
                        let callout = try view.find(AllWeatherPanel.self).find(MomentCallout.self)
                        actualScrubbingButtons = identifiers.map { (try? callout.find(viewWithAccessibilityIdentifier: $0)) != nil }
                        let words = try callout.find(text: "Migraine started at 3:30\u{202F}PM")
                        actualWordsTakeTouches = words.allowsHitTesting()
                        actualWordsAreHidden = try words.accessibilityHidden()
                        try view.find(OverlaidChart.self).actualView().scrub(.drag(onePM))
                    }
                    try await sut.inspection.inspect { view in
                        actualCalloutsScrubbingNothing = view.findAll(MomentCallout.self).count
                        try view.find(OverlaidChart.self).actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        let callout = try view.find(AllWeatherPanel.self).find(MomentCallout.self)
                        actualHeldButtons = identifiers.map { (try? callout.find(viewWithAccessibilityIdentifier: $0)) != nil }
                        actualHeldWords = callout.findAll(ViewType.Text.self).count
                        actualChartHeld = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                        actualLabels = try ["clearMoment", "addMigraine"].map {
                            try callout.find(viewWithAccessibilityIdentifier: $0).button().accessibilityLabel().string()
                        }
                        if byVoiceOver {
                            try view.find(viewWithAccessibilityIdentifier: "allWeatherChart")
                                .accessibilityActions().find(button: "Add a migraine here").tap()
                        } else {
                            try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                        }
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(AllWeatherPanel.self).find(AddedMigraineCallout.self)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try view.find(AllWeatherPanel.self).actualView().marks.marked.count == 2 else {
                                throw InspectionError.notSupported("Not marked yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualMarks = try view.find(AllWeatherPanel.self).actualView().marks.marked.map(\.start).sorted()
                        let added = try view.find(AllWeatherPanel.self).find(AddedMigraineCallout.self)
                        actualAddedButtons = ["Undo", "Change time"].map { (try? added.find(button: $0)) != nil }
                    }
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        chart.scrub(.drag(onePM))
                        chart.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(MomentCallout.self).actualView().clear()
                    }
                    try await sut.inspection.inspect { view in
                        actualSelectedAfterClear = try view.find(OverlaidChart.self).actualView().selected?.interval.start
                    }
                    actualLoggedStarts = try await Container.migraineLogStore()
                        .entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute().map(\.start).sorted()
                }

                let expectedStarts = [onePM, Date(timeIntervalSince1970: 1_797_348_600)]
                #expect(actualScrubbingButtons == [false, false, false])
                #expect(actualWordsTakeTouches == false)
                #expect(actualWordsAreHidden == true)
                #expect(actualCalloutsScrubbingNothing == 0)
                #expect(actualHeldButtons == [true, false, true])
                // The add button's own.
                #expect(actualHeldWords == 1)
                #expect(actualChartHeld?.hasSuffix("No migraine started.") == true)
                #expect(actualLabels == ["Clear", "Add a migraine here"])
                #expect(actualAddedButtons == [true, true])
                #expect(actualMarks == expectedStarts)
                #expect(actualLoggedStarts == expectedStarts)
                #expect(actualSelectedAfterClear == nil)
            }
        }
    }

    // VoiceOver's swipe down on the plot goes to a moment and then the hour before it, its swipe up back.
    @Test func voiceOverStepsTheMomentOnThePlot() async throws {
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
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
                var actualFirst: Date?
                var actualSecond: Date?
                var actualThird: Date?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The air's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard air.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        // What the plot's adjustable action calls: ViewInspector can't call one on iOS 16 or later.
                        try view.find(OverlaidChart.self).actualView().adjust(.decrement)
                    }
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        actualFirst = chart.selected?.interval.start
                        chart.adjust(.decrement)
                    }
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        actualSecond = chart.selected?.interval.start
                        chart.adjust(.increment)
                    }
                    try await sut.inspection.inspect { view in
                        actualThird = try view.find(OverlaidChart.self).actualView().selected?.interval.start
                    }
                }

                let first = try #require(actualFirst)
                #expect(actualSecond == first.addingTimeInterval(-3_600))
                #expect(actualThird == first)
            }
        }
    }

    // The button under the chart hides every mark, in the caption and for VoiceOver too.
    @Test func hidingTheMarksHidesThemOnThePlot() async throws {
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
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
                var actualMarks: Int?
                var actualCaption: Bool?
                var actualValue: String?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The air's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard air.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Hide migraines").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualMarks = try view.find(AllWeatherPanel.self).actualView().marks.marked.count
                        actualCaption = (try? view.find(text: "Each line spans its low to high.")) != nil
                        actualValue = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                    }
                }

                #expect(actualMarks == 0)
                #expect(actualCaption == true)
                #expect(actualValue?.hasSuffix("Migraines hidden.") == true)
            }
        }
    }

    // A tap on the temperature in the key brings it forward, with its own low and high written on the
    // plot; a tap on the humidity brings it forward too, with no figures; a second tap on the temperature
    // leaves the humidity alone forward, and one on that puts every line back.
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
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
                let temperature = OverlaidSeries.weather(.temperature)
                let humidity = OverlaidSeries.weather(.humidity)
                let expectedForward: [Set<OverlaidSeries>] = [[], [temperature], [temperature, humidity], [humidity], []]
                let expectedExtremes: [OverlaidChartOverlay.Extremes?] = [
                    nil, .init(low: "Low -17°F", high: "High 66°F"), nil, .init(low: "Low 50%", high: "High 70%"), nil
                ]
                var actualForward: [Set<OverlaidSeries>] = []
                var actualExtremes: [OverlaidChartOverlay.Extremes?] = []
                var actualHeld: [Set<OverlaidSeries>] = []

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The air's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard air.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    for key in ["temperatureKey", "humidityKey", "temperatureKey", "humidityKey", nil] {
                        try await sut.inspection.inspect { view in
                            let chart = try view.find(OverlaidChart.self).actualView()
                            actualForward.append(chart.forward)
                            actualExtremes.append(chart.extremes)
                            actualHeld.append(try view.find(SeriesKey.self).actualView().forward)
                            if let key { try view.find(viewWithAccessibilityIdentifier: key).button().tap() }
                        }
                    }
                }

                #expect(actualForward == expectedForward)
                #expect(actualExtremes == expectedExtremes)
                #expect(actualHeld == expectedForward)
            }
        }
    }

    // Over the month each line is a day's average, which the caption says; the key still holds the newest
    // hours' own values, and no forecast is drawn.
    @Test func overTheMonthTheLinesAreAveragesAndTheKeyIsNot() async throws {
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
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
                var actualCaption: Bool?
                var actualLabels: [String] = []
                var actualPoints: [[Double]] = []
                var actualForecasts: [Int] = []

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The air's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard air.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.month)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try view.find(AllWeatherPanel.self).actualView().charts.period == .month else {
                                throw InspectionError.notSupported("Another period")
                            }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await sut.inspection.inspect { view in
                        actualCaption = (try? view.find(text: "Daily averages, each low to high. Upright: migraines.")) != nil
                        actualLabels = try view.find(SeriesKey.self).actualView().entries.map(\.value)
                        let weather = try view.find(OverlaidChart.self).actualView().plot.weather
                        actualPoints = weather.map { $0.segments.flatMap { $0.map(\.value) } }
                        actualForecasts = weather.map(\.forecast.count)
                    }
                }

                #expect(actualCaption == true)
                #expect(actualLabels == ["1009 hPa", "60°F", "50%", "30, Good"])
                #expect(actualPoints.map(\.count) == [1, 1, 1, 1])
                #expect(actualForecasts == [0, 0, 0, 0])
            }
        }
    }

    // The air stops at 1:00 PM and the weather at 3:00: the header names the newest hour, and the air's
    // entry in the key the hour its value is from.
    @Test func aSeriesWhoseNewestValueIsOlderSaysWhen() async throws {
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
                        airQuality: hour < 2 ? nil : AirQuality(usAirQualityIndex: 30 + Double(hour))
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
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
                var actualTimes: [String?] = []
                var actualLabels: [String] = []
                var actualHeader: String?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The air's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            let chart = try view.find(viewWithAccessibilityIdentifier: "allWeatherChart").accessibilityValue().string()
                            guard air.contains("Then the forecast"), chart.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let entries = try view.find(SeriesKey.self).actualView().entries
                        actualTimes = entries.map(\.time)
                        actualLabels = entries.map(\.value)
                        actualHeader = try view.find(AllWeatherHeader.self).actualView().time
                    }
                }

                #expect(actualTimes.prefix(3) == [nil, nil, nil])
                #expect(actualTimes.last??.contains("1:00") == true)
                #expect(actualHeader?.hasPrefix("Latest: Dec 15, 3:00") == true)
                #expect(actualLabels == ["1009 hPa", "60°F", "50%", "32, Good"])
            }
        }
    }

    // A pick whose chip is gone, as when the person turned the feature off, is the pressure's.
    @Test func allTheWeatherPickedWithoutItsChipIsThePressure() {
        let offered: [HistorySeries] = [.pressure, .temperature, .humidity, .airQuality]

        #expect(HistorySeries.allWeather.resolved(among: offered) == .pressure)
        #expect(HistorySeries.allWeather.resolved(among: [.allWeather] + offered) == .allWeather)
        #expect(HistorySeries.first(with: []) == .pressure)
        #expect(HistorySeries.first(with: [.allWeatherChart]) == .allWeather)
    }
}

/// The units the person may read the weather in, with the words at 1:00 PM: 1011 hPa and 62 °F.
enum AllWeatherUnits: CaseIterable, Sendable {
    case us
    case metric

    var pressureUnit: PressureUnit { self == .us ? .inchesOfMercury : .hectopascals }
    var temperatureUnit: TemperatureUnit { self == .us ? .fahrenheit : .celsius }
    var pressure: String { self == .us ? "29.85 inHg" : "1011 hPa" }
    var spokenPressure: String { self == .us ? "29.85 inches of mercury" : "1011 hectopascals" }
    var temperature: String { self == .us ? "62°F" : "17°C" }
    var spokenTemperature: String { self == .us ? "62 degrees Fahrenheit" : "17 degrees Celsius" }
}
