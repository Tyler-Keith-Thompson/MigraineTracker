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
import PressureHistory
import PressureTimelineModule
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// The forecast on the temperature's, the humidity's and the air quality index's lines. The pressure
// history and the log are the real ones, in memory. The wall clock is a mock at Tuesday, December 15,
// 2026, 3:52 PM UTC, and the screen writes times in UTC for en_US. Seven hours of the weather, one
// reading an hour from 8:52 PM to 3:52 PM at Denver's place, each at 60 °F, 50% and an index of 30, so
// each line's last point is 3:00 PM; a migraine at 3:30 PM. The forecast, read through the mocked
// services, holds every hour from 3:00 PM for four days: 1009 hPa and 55 °F at 3:00 PM, each 1 lower
// each hour on, the humidity 67% plus the hour's place in a run of four, and the air an index of 45
// plus the same. The hour holding now is the past's, so the screen draws each from 4:00 PM.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewConditionForecastTests {
    // A week looks three days ahead: each condition's dashes go from 4:00 PM to 3:00 PM on Friday,
    // the caption says so, VoiceOver hears the forecast's range after the line's, and each axis
    // reaches the span's end.
    @Test func aWeeksTemperatureHumidityAndAirQualityLinesEachGoOnAsTheForecast() async throws {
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
                        conditions: WeatherConditions(temperature: Measurement(value: 60, unit: .fahrenheit), relativeHumidity: 50),
                        airQuality: AirQuality(usAirQualityIndex: 30)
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
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let expectedTimes = (1 ... 72).map { threePM.addingTimeInterval(Double($0) * 3_600) }
                let expectedFirstValues: [Double] = [54, 68, 46]
                let expectedEnd = now.addingTimeInterval(3 * 86_400)
                let expectedValues = [
                    "All at 60 degrees Fahrenheit. Then the forecast, from -17 to 54 degrees Fahrenheit. 1 migraine marked.",
                    "All at 50 percent. Then the forecast, from 67 to 70 percent. 1 migraine marked.",
                    "All at 30, good. Then the forecast, from 45 to 48, good. Higher is worse. 1 migraine marked."
                ]
                let expectedCaptions = [
                    "Temperature in °F. Dashed: the forecast. Upright: migraines",
                    "Relative humidity in %. Dashed: the forecast. Upright: migraines",
                    "US Air Quality Index, 0 to 500, higher is worse. Dashed: the forecast. Upright: migraines"
                ]
                let charts = [("Temperature", "temperatureTimeline"), ("Humidity", "humidityTimeline"), ("Air", "airQualityTimeline")]
                var actualTimes: [[Date]] = []
                var actualFirstValues: [Double] = []
                var actualEnds: [Date] = []
                var actualValues: [String] = []
                var actualCaptions: [String] = []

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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    // The air's forecast is drawn last, once it rides on the weather's hours.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(button: "Air").tap()
                            guard try view.find(ConditionTimelinePanel.self).actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    for (chip, identifier) in charts {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            let panel = try view.find(ConditionTimelinePanel.self).actualView()
                            let points = panel.forecast?.segments.flatMap(\.points) ?? []
                            actualTimes.append(points.map(\.time))
                            actualFirstValues.append(contentsOf: points.prefix(1).map { $0.value.rounded() })
                            actualEnds.append(panel.interval.end)
                            actualValues.append(try view.find(viewWithAccessibilityIdentifier: identifier).accessibilityValue().string())
                            actualCaptions.append(contentsOf: expectedCaptions.filter { (try? view.find(text: $0)) != nil })
                        }
                    }
                }

                #expect(actualTimes == Array(repeating: expectedTimes, count: 3))
                #expect(actualFirstValues == expectedFirstValues)
                #expect(actualEnds == Array(repeating: expectedEnd, count: 3))
                #expect(actualValues == expectedValues)
                #expect(actualCaptions == expectedCaptions)
                verify(airQualityService).hourlyAirQualityForecast(at: .value(place), from: .value(now)).called(.once)
            }
        }
    }

    // The air quality forecast fails: its chart stops at 3:00 PM, with no dashes after it, while the
    // pressure's, the temperature's and the humidity's go on as the forecast.
    @Test(arguments: [AirQualityHistoryError.transportFailed, .unavailable, .rejected, .malformedResponse])
    func anAirQualityForecastThatCanNotBeReadLeavesOnlyTheAirQualityChartWithoutOne(error: AirQualityHistoryError) async throws {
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
                        conditions: WeatherConditions(temperature: Measurement(value: 60, unit: .fahrenheit), relativeHumidity: 50),
                        airQuality: AirQuality(usAirQualityIndex: 30)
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
                let asked = SingleValueSubject<Void>()
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask<[AirQualityReading]> {
                        try? asked.send()
                        throw error
                    }
                    .eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let expectedCounts = [72, 72, 72, 0]
                let expectedAirCaption = "US Air Quality Index, 0 to 500, higher is worse. Upright: migraines"
                var actualCounts: [Int] = []
                var actualAirCaption: String?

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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await asked.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let panels = view.findAll(PressureTimelinePanel.self)
                            let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                            guard try panel.actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        actualCounts.append(try panel.actualView().forecast?.segments.flatMap(\.points).count ?? 0)
                    }
                    for chip in ["Temperature", "Humidity", "Air"] {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            let panel = try view.find(ConditionTimelinePanel.self).actualView()
                            actualCounts.append(panel.forecast?.segments.flatMap(\.points).count ?? 0)
                            if chip == "Air" {
                                actualAirCaption = try? view.find(text: expectedAirCaption).string()
                            }
                        }
                    }
                }

                #expect(actualCounts == expectedCounts)
                #expect(actualAirCaption == expectedAirCaption)
            }
        }
    }

    // The air quality forecast never answers: the weather's forecast is drawn without waiting for it,
    // and after ten seconds by the screen's clock the air's read is given up, its request cancelled,
    // and its chart stops where the history does while the temperature's goes on.
    @Test func anAirQualityForecastThatDoesNotAnswerWithinTenSecondsLeavesOnlyTheAirQualityChartWithoutOne() async throws {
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
                        conditions: WeatherConditions(temperature: Measurement(value: 60, unit: .fahrenheit), relativeHumidity: 50),
                        airQuality: AirQuality(usAirQualityIndex: 30)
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
                let asked = SingleValueSubject<Void>()
                let cancelled = SingleValueSubject<Void>()
                let never = SingleValueSubject<[AirQualityReading]>()
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask<[AirQualityReading]> {
                        try? asked.send()
                        do {
                            return try await never.execute()
                        } catch {
                            try? cancelled.send()
                            throw error
                        }
                    }
                    .eraseToAnyUnitOfWork()
                }
                let testClock = TestClock()
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(testClock) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let expectedCountsBefore = [72, 0]
                let expectedCountsAfter = [72, 0]
                var actualCountsBefore: [Int] = []
                var actualCountsAfter: [Int] = []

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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await asked.execute()
                    // The temperature's dashes show while the air's read still waits.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(button: "Temperature").tap()
                            guard try view.find(ConditionTimelinePanel.self).actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    for chip in ["Temperature", "Air"] {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            let forecast = try view.find(ConditionTimelinePanel.self).actualView().forecast
                            actualCountsBefore.append(forecast?.segments.flatMap(\.points).count ?? 0)
                        }
                    }
                    // The air's timeout is the one sleep left on the clock once the weather's answered.
                    try await wait(until: (try? await testClock.checkSuspension()) == nil, timeout: .seconds(5))

                    await testClock.advance(by: .seconds(10))

                    try await cancelled.execute()
                    for chip in ["Temperature", "Air"] {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            let forecast = try view.find(ConditionTimelinePanel.self).actualView().forecast
                            actualCountsAfter.append(forecast?.segments.flatMap(\.points).count ?? 0)
                        }
                    }
                }

                #expect(actualCountsBefore == expectedCountsBefore)
                #expect(actualCountsAfter == expectedCountsAfter)
            }
        }
    }

    // 6:00 PM, two hours into the forecast, held on each condition's chart: the chart's value is the
    // forecast's, written as the forecast's, and so is every other one "All readings" opens; no
    // migraine can be added there, so the callout has no button and VoiceOver no action for it, and
    // VoiceOver hears each forecast named.
    @Test func aMomentInTheForecastReadsEachConditionsForecastAndOffersNoMigraine() async throws {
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
                        conditions: WeatherConditions(temperature: Measurement(value: 60, unit: .fahrenheit), relativeHumidity: 50),
                        airQuality: AirQuality(usAirQualityIndex: 30)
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
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let sixPM = Date(timeIntervalSince1970: 1_797_357_600)
                let time = "Dec 15, 6:00\u{2009}–\u{2009}7:00\u{202F}PM"
                let pressure = ["Weather, sea level", "Forecast: 1006 hPa", "-3.0 hPa in 3 h"]
                let barometer = ["Your phone's barometer", "No reading", "— in 3 h"]
                let expected = [
                    [time, "Forecast: 52°F", "No migraine started"] + pressure + barometer
                        + ["Humidity", "Forecast: 70%", "Air quality", "Forecast: 48, Good", "All readings"],
                    [time, "Forecast: 70%", "No migraine started"] + pressure + barometer
                        + ["Temperature", "Forecast: 52°F", "Air quality", "Forecast: 48, Good", "All readings"],
                    [time, "Forecast: 48, Good", "No migraine started"] + pressure + barometer
                        + ["Temperature", "Forecast: 52°F", "Humidity", "Forecast: 70%", "All readings"]
                ]
                let expectedSpoken = "December 15, 2026, 6:00\u{2009}–\u{2009}7:00\u{202F}PM. "
                    + "Forecast sea-level pressure 1006 hectopascals, change over 3 hours -3.0 hectopascals. "
                    + "Phone barometer pressure, no reading. Forecast temperature 52 degrees Fahrenheit. "
                    + "Forecast relative humidity 70 percent. Forecast US Air Quality Index 48, good. No migraine started."
                let charts = [("Temperature", "temperatureTimeline"), ("Humidity", "humidityTimeline"), ("Air", "airQualityTimeline")]
                var actual: [[String]] = []
                var actualSpoken: [String] = []
                var actualAddButtons: [Bool] = []
                var actualAddActions: [Bool] = []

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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(button: "Air").tap()
                            guard try view.find(ConditionTimelinePanel.self).actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    for (chip, identifier) in charts {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            let panel = try view.find(ConditionTimelinePanel.self).actualView()
                            panel.scrub(.drag(sixPM.addingTimeInterval(1_200)))
                            panel.scrub(.lift)
                        }
                        // "All readings" stays open from one chart to the next once tapped.
                        if actual.isEmpty {
                            try await sut.inspection.inspect { view in
                                try view.find(viewWithAccessibilityIdentifier: "allReadings").button().tap()
                            }
                        }
                        try await sut.inspection.inspect { view in
                            actual.append(try view.find(MomentCallout.self).findAll(ViewType.Text.self).map { try $0.string() })
                            let chart = try view.find(viewWithAccessibilityIdentifier: identifier)
                            actualSpoken.append(try chart.accessibilityValue().string())
                            actualAddButtons.append((try? view.find(viewWithAccessibilityIdentifier: "addMigraine")) != nil)
                            actualAddActions.append((try? chart.accessibilityActions().find(button: "Add a migraine here")) != nil)
                        }
                    }
                }

                #expect(actual == expected)
                #expect(actualSpoken == Array(repeating: expectedSpoken, count: 3))
                #expect(actualAddButtons == [false, false, false])
                #expect(actualAddActions == [false, false, false])
            }
        }
    }

    // A month and the whole history show no forecast on any condition's chart, and ask for none: the
    // week's read, when the screen appears, is the only one.
    @Test func aMonthAndTheWholeHistoryShowNoConditionForecast() async throws {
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
                        conditions: WeatherConditions(temperature: Measurement(value: 60, unit: .fahrenheit), relativeHumidity: 50),
                        airQuality: AirQuality(usAirQualityIndex: 30)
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
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let expectedCounts = Array(repeating: 0, count: 6)
                let expectedEnds = Array(repeating: now, count: 6)
                var actualCounts: [Int] = []
                var actualEnds: [Date] = []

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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(button: "Air").tap()
                            guard try view.find(ConditionTimelinePanel.self).actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    for period in [HistoryPeriod.month, .all] {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: period)
                        }
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                guard try view.find(ConditionTimelinePanel.self).actualView().period == period else {
                                    throw InspectionError.notSupported("Not the period yet")
                                }
                            }) != nil,
                            timeout: .seconds(5)
                        )
                        for chip in ["Temperature", "Humidity", "Air"] {
                            try await sut.inspection.inspect { view in
                                try view.find(button: chip).tap()
                            }
                            try await sut.inspection.inspect { view in
                                let panel = try view.find(ConditionTimelinePanel.self).actualView()
                                actualCounts.append(panel.forecast?.segments.flatMap(\.points).count ?? 0)
                                actualEnds.append(panel.interval.end)
                            }
                        }
                    }
                }

                #expect(actualCounts == expectedCounts)
                #expect(actualEnds == expectedEnds)
                verify(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).called(.once)
            }
        }
    }
}
