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
@testable import HistoryFeature

// The chart of all the weather, which the person tries from Settings. The pressure history and the log
// are the real ones, in memory; Health is a mock not asked yet. The wall clock is a mock at Tuesday,
// December 15, 2026, 3:52 PM UTC, and the screen writes times in UTC for en_US. Seven hours of the
// weather, one reading an hour from 9:52 AM to 3:52 PM at Denver's place: 1009 hPa, 60 °F, 50% and an
// index of 30 at 3:00 PM, each 1 higher for each hour before it; a migraine at 3:30 PM. The forecast
// holds every hour from 3:00 PM for four days: 1009 hPa and 55 °F at 3:00 PM, each 1 lower each hour
// on, and the humidity 67% and the air's index 45, each plus the hour's place in a run of four. The
// hour holding now is the past's, so the bands draw each from 4:00 PM.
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

    // Its chip comes first and is the one picked: four bands over one span of time, from a
    // week ago to three days ahead, each with its newest value; the migraine is marked through
    // them, and VoiceOver hears what each line holds. Another chip still draws its own chart.
    @Test func turnedOnHistoryOpensOnTheFourBandsOverOneSpanWithTheMigraineMarked() async throws {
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
                        + "Then the forecast, from 937 to 1008 hectopascals. 1 migraine marked.",
                    "Latest 60 degrees Fahrenheit. From 60 to 66 degrees Fahrenheit. "
                        + "Then the forecast, from -17 to 54 degrees Fahrenheit. 1 migraine marked.",
                    "Latest 50 percent. From 50 to 56 percent. Then the forecast, from 67 to 70 percent. 1 migraine marked.",
                    "Latest 30, good. From 30 to 36, good. Then the forecast, from 45 to 48, good. 1 migraine marked."
                ]
                let bands = ["pressureBand", "temperatureBand", "humidityBand", "airQualityBand"]
                var actualChips: [HistorySeries] = []
                var actualTitles: [String] = []
                var actualLabels: [String?] = []
                var actualDomains: [ClosedRange<Date>] = []
                var actualValues: [String] = []
                var actualMarks: [Date] = []
                var actualCaption: Bool?
                var actualTimedBands: [WeatherBand.Quantity] = []
                var actualPanelsAfterAnotherChip: Int?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The last band's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualChips = try view.find(HistorySeriesPicker.self).actualView().offered
                        let panel = try view.find(AllWeatherPanel.self)
                        let labels = try panel.findAll(WeatherBandLabel.self).map { try $0.actualView() }
                        actualTitles = labels.map(\.title)
                        actualLabels = labels.map(\.value)
                        let charts = try panel.findAll(WeatherBandChart.self).map { try $0.actualView() }
                        actualDomains = charts.map(\.span.domain)
                        actualTimedBands = charts.filter(\.showsTimes).map(\.band.quantity)
                        actualValues = try bands.map { try view.find(viewWithAccessibilityIdentifier: $0).accessibilityValue().string() }
                        actualMarks = try panel.actualView().marks.marked.map(\.start)
                        actualCaption = (try? view.find(text: "Dashed: the forecast. Dashed lines: migraines")) != nil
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
                #expect(actualDomains == Array(repeating: expectedStart ... expectedEnd, count: 4))
                #expect(actualTimedBands == [.airQuality])
                #expect(actualValues == expectedValues)
                #expect(actualMarks == [Date(timeIntervalSince1970: 1_797_348_600)])
                #expect(actualCaption == true)
                #expect(actualPanelsAfterAnotherChip == 0)
            }
        }
    }

    // A finger on the last band at 1:20 PM selects 1:00 PM on every one: each label shows that hour's
    // value in the person's units, and each band tells VoiceOver the time and all four, its own first.
    @Test(arguments: AllWeatherUnits.allCases) func aMomentHeldReadsEveryBandsValueInThePersonsUnits(units: AllWeatherUnits) async throws {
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
                let expectedValues = [
                    [pressure, temperature, humidity, airQuality],
                    [temperature, pressure, humidity, airQuality],
                    [humidity, pressure, temperature, airQuality],
                    [airQuality, pressure, temperature, humidity]
                ].map { ([time] + $0 + [started]).joined(separator: " ") }
                let bands = ["pressureBand", "temperatureBand", "humidityBand", "airQualityBand"]
                var actualLabels: [String?] = []
                var actualValues: [String] = []
                var actualSelected: [Date?] = []

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The last band's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let band = try #require(view.findAll(WeatherBandChart.self).last).actualView()
                        band.scrub(.drag(onePM.addingTimeInterval(1_200)))
                        band.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualLabels = try view.find(AllWeatherPanel.self).findAll(WeatherBandLabel.self).map { try $0.actualView().value }
                        actualValues = try bands.map { try view.find(viewWithAccessibilityIdentifier: $0).accessibilityValue().string() }
                    }
                    try await sut.inspection.inspect { view in
                        actualSelected = try view.findAll(WeatherBandChart.self).map { try $0.actualView().selected?.interval.start }
                    }
                }

                #expect(actualLabels == expectedLabels)
                // The time's own spaces are the formatter's, which its tests pin.
                #expect(actualValues.map { $0.filter { !$0.isWhitespace } } == expectedValues.map { $0.filter { !$0.isWhitespace } })
                #expect(actualSelected == Array(repeating: onePM, count: 4))
            }
        }
    }

    // 6:00 PM is the forecast's: each value says so, for VoiceOver too, and no migraine can be added.
    @Test func aMomentInTheForecastReadsEveryBandAsTheForecastsAndOffersNoMigraine() async throws {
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
                let bands = ["pressureBand", "temperatureBand", "humidityBand", "airQualityBand"]
                let expectedLabels = ["Forecast: 1006 hPa", "Forecast: 52°F", "Forecast: 70%", "Forecast: 48, Good"]
                let expectedPhrases = [
                    "Forecast sea-level pressure 1006 hectopascals.", "Forecast temperature 52 degrees Fahrenheit.",
                    "Forecast relative humidity 70 percent.", "Forecast US Air Quality Index 48, good."
                ]
                var actualLabels: [String?] = []
                var actualValues: [String] = []
                var actualCallouts: Int?
                var actualAddButton: Bool?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The last band's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let band = try #require(view.findAll(WeatherBandChart.self).last).actualView()
                        band.scrub(.drag(Date(timeIntervalSince1970: 1_797_357_600)))
                        band.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualLabels = try view.find(AllWeatherPanel.self).findAll(WeatherBandLabel.self).map { try $0.actualView().value }
                        actualValues = try bands.map { try view.find(viewWithAccessibilityIdentifier: $0).accessibilityValue().string() }
                    }
                    try await sut.inspection.inspect { view in
                        actualCallouts = view.findAll(MomentCallout.self).count
                        actualAddButton = (try? view.find(viewWithAccessibilityIdentifier: "addMigraine")) != nil
                    }
                }

                #expect(actualLabels == expectedLabels)
                for value in actualValues {
                    for phrase in expectedPhrases {
                        #expect(value.localizedStandardContains(phrase), "\(value)")
                    }
                }
                #expect(actualValues.count == 4)
                #expect(actualCallouts == 1)
                #expect(actualAddButton == false)
            }
        }
    }

    // No reading carries the air: its band says so, the others draw, the times go under the humidity,
    // and a moment says there is no reading of it.
    @Test func aBandWithNoDataSaysSoInItsPlace() async throws {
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
                var actualWords: Bool?
                var actualBands: [WeatherBand.Quantity] = []
                var actualTimedBands: [WeatherBand.Quantity] = []
                var actualLabels: [String?] = []
                var actualValue: String?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The last band's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let value = try view.find(viewWithAccessibilityIdentifier: "humidityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualWords = (try? view.find(text: "No air quality data for this period yet.")) != nil
                        let charts = try view.findAll(WeatherBandChart.self).map { try $0.actualView() }
                        actualBands = charts.map(\.band.quantity)
                        actualTimedBands = charts.filter(\.showsTimes).map(\.band.quantity)
                    }
                    try await sut.inspection.inspect { view in
                        let band = try #require(view.findAll(WeatherBandChart.self).last).actualView()
                        band.scrub(.drag(Date(timeIntervalSince1970: 1_797_339_600)))
                        band.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualLabels = try view.findAll(WeatherBandLabel.self).map { try $0.actualView().value }
                        actualValue = try view.find(viewWithAccessibilityIdentifier: "pressureBand").accessibilityValue().string()
                    }
                }

                #expect(actualWords == true)
                #expect(actualBands == [.pressure, .temperature, .humidity])
                #expect(actualTimedBands == [.humidity])
                #expect(actualLabels == ["1011 hPa", "62°F", "52%", nil])
                #expect(actualValue?.contains("US Air Quality Index, no reading.") == true)
            }
        }
    }

    // The callout under the bands, with a moment held: no "All readings", as every value is over it; its
    // button adds a migraine there, marked through every band; × lets go of the moment.
    @Test func aMigraineAddedFromAHeldMomentIsMarkedThroughEveryBand() async throws {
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
                var actualAllReadings: Bool?
                var actualMarks: [Date] = []
                var actualLoggedStarts: [Date] = []
                var actualSelectedAfterClear: [Date?] = []

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The last band's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let band = try #require(view.findAll(WeatherBandChart.self).last).actualView()
                        band.scrub(.drag(onePM))
                        band.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualAllReadings = (try? view.find(button: "All readings")) != nil
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(AddedMigraineCallout.self) }) != nil,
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
                    }
                    try await sut.inspection.inspect { view in
                        let band = try #require(view.findAll(WeatherBandChart.self).last).actualView()
                        band.scrub(.drag(onePM))
                        band.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(MomentCallout.self).actualView().clear()
                    }
                    try await sut.inspection.inspect { view in
                        actualSelectedAfterClear = try view.findAll(WeatherBandChart.self).map { try $0.actualView().selected?.interval.start }
                    }
                    actualLoggedStarts = try await Container.migraineLogStore()
                        .entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute().map(\.start).sorted()
                }

                let expectedStarts = [onePM, Date(timeIntervalSince1970: 1_797_348_600)]
                #expect(actualAllReadings == false)
                #expect(actualMarks == expectedStarts)
                #expect(actualLoggedStarts == expectedStarts)
                #expect(actualSelectedAfterClear == [nil, nil, nil, nil])
            }
        }
    }

    // VoiceOver's swipe down on one band goes to a moment on every one, and its swipe up the next.
    @Test func voiceOverStepsTheMomentOnEveryBand() async throws {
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
                var actualFirst: [Date?] = []
                var actualSecond: [Date?] = []

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The last band's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let band = try #require(view.findAll(WeatherBandChart.self).first)
                        try band.actualView().adjust(.decrement)
                    }
                    try await sut.inspection.inspect { view in
                        let bands = view.findAll(WeatherBandChart.self)
                        actualFirst = try bands.map { try $0.actualView().selected?.interval.start }
                        try #require(bands.last).actualView().adjust(.decrement)
                    }
                    try await sut.inspection.inspect { view in
                        actualSecond = try view.findAll(WeatherBandChart.self).map { try $0.actualView().selected?.interval.start }
                    }
                }

                let first = try #require(actualFirst.first ?? nil)
                let second = try #require(actualSecond.first ?? nil)
                #expect(actualFirst == Array(repeating: first, count: 4))
                #expect(actualSecond == Array(repeating: second, count: 4))
                #expect(second == first.addingTimeInterval(-3_600))
            }
        }
    }

    // The button under the chart hides every mark, in the caption and for VoiceOver too.
    @Test func hidingTheMarksHidesThemOnEveryBand() async throws {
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
                let bands = ["pressureBand", "temperatureBand", "humidityBand", "airQualityBand"]
                var actualMarks: Int?
                var actualCaption: Bool?
                var actualValues: [String] = []

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The last band's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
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
                        actualCaption = (try? view.find(text: "Dashed: the forecast")) != nil
                        actualValues = try bands.map { try view.find(viewWithAccessibilityIdentifier: $0).accessibilityValue().string() }
                    }
                }

                #expect(actualMarks == 0)
                #expect(actualCaption == true)
                #expect(actualValues.allSatisfy { !$0.contains("1 migraine marked") })
            }
        }
    }

    // The air stops at 1:00 PM and the weather at 3:00: the header names the newest hour, and the air's
    // label the hour its value is from.
    @Test func aBandWhoseNewestValueIsOlderSaysWhen() async throws {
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
                var actualLabels: [String?] = []

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    // The last band's forecast is drawn last.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let labels = try view.findAll(WeatherBandLabel.self).map { try $0.actualView() }
                        actualTimes = labels.map(\.time)
                        actualLabels = labels.map(\.value)
                    }
                }

                #expect(actualTimes.prefix(3) == [nil, nil, nil])
                #expect(actualTimes.last??.contains("1:00") == true)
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
