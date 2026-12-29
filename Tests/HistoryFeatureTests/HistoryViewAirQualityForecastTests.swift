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

// Each condition chart's forecast standing on its own read: drawn with no history in the period,
// kept when the other read fails, and an axis that ends at now on a chart without one. The pressure
// history and the log are the real ones, in memory. The wall clock is a mock at Tuesday, December
// 15, 2026, 3:52 PM UTC, and the screen writes times in UTC for en_US. Seven hours of the weather,
// one reading an hour from 8:52 PM to 3:52 PM at Denver's place, each at 60 °F and 50% (and an
// index of 30 where the test says so), so each line's last point is 3:00 PM; a migraine at 3:30 PM.
// The forecasts, read through the mocked services, hold every hour from 3:00 PM for four days, the
// temperature 55 °F at 3:00 PM and 1 lower each hour on, the humidity 67% plus the hour's place in a
// run of four, and the air an index of 45 plus the same. The hour holding now is the past's, so the
// screen draws each from 4:00 PM, for three days over a week.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewAirQualityForecastTests {
    // The weather's readings carry no air, so the air quality chart has no history in the week: it
    // draws the forecast alone, dashed from 4:00 PM over the shaded span, rather than saying the
    // period has no data, and VoiceOver hears the forecast's range.
    @Test func aConditionWithNoHistoryInThePeriodDrawsItsForecastAlone() async throws {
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
                        conditions: WeatherConditions(temperature: Measurement(value: 60, unit: .fahrenheit), relativeHumidity: 50)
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
                let expectedEnd = now.addingTimeInterval(3 * 86_400)
                let expectedValue = "Only the forecast, from 45 to 48, good. Higher is worse. 1 migraine marked."
                let expectedCaption = "US Air Quality Index, 0 to 500, higher is worse. Dashed: the forecast. Upright: migraines"
                var actualHistoryPoints: Int?
                var actualTimes: [Date]?
                var actualEnd: Date?
                var actualValue: String?
                var actualCaption: String?
                var actualNothingToChart: String?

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

                    try await sut.inspection.inspect { view in
                        let panel = try view.find(ConditionTimelinePanel.self).actualView()
                        actualHistoryPoints = panel.timeline.segments.flatMap(\.points).count
                        actualTimes = panel.forecast?.segments.flatMap(\.points).map(\.time)
                        actualEnd = panel.interval.end
                        actualValue = try view.find(viewWithAccessibilityIdentifier: "airQualityTimeline").accessibilityValue().string()
                        actualCaption = try? view.find(text: expectedCaption).string()
                        actualNothingToChart = try? view.find(text: "No air quality data for this period yet.").string()
                    }
                }

                #expect(actualHistoryPoints == 0)
                #expect(actualTimes == expectedTimes)
                #expect(actualEnd == expectedEnd)
                #expect(actualValue == expectedValue)
                #expect(actualCaption == expectedCaption)
                #expect(actualNothingToChart == nil)
            }
        }
    }

    // No air in the week's history and an air quality forecast that can't be read: nothing to draw,
    // so the chart says the period has no data, and draws no chart.
    @Test func aConditionWithNeitherHistoryNorAForecastSaysThePeriodHasNoData() async throws {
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
                        conditions: WeatherConditions(temperature: Measurement(value: 60, unit: .fahrenheit), relativeHumidity: 50)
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
                        throw AirQualityHistoryError.unavailable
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
                let expectedWords = "No air quality data for this period yet."
                var actualWords: String?
                var actualChart = true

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
                    // The weather's forecast is drawn once both reads have ended, the air's having failed.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(button: "Temperature").tap()
                            guard try view.find(ConditionTimelinePanel.self).actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        try view.find(button: "Air").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualWords = try? view.find(text: expectedWords).string()
                        actualChart = (try? view.find(viewWithAccessibilityIdentifier: "airQualityTimeline")) != nil
                    }
                }

                #expect(actualWords == expectedWords)
                #expect(!actualChart)
            }
        }
    }

    // The weather's forecast fails while the air's answers: the air quality chart keeps its dashes,
    // from 4:00 PM for three days, and its axis reaches there, while the pressure's and the
    // temperature's, which have no forecast, stop at now.
    @Test(arguments: [WeatherHistoryError.transportFailed, .unavailable, .rejected, .malformedResponse])
    func aWeatherForecastThatCanNotBeReadLeavesTheAirQualityChartItsForecast(error: WeatherHistoryError) async throws {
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
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask<WeatherForecast> { throw error }.eraseToAnyUnitOfWork()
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
                let expectedFirstValue = 46.0
                let expectedCounts = [0, 0]
                let expectedEnds = [now, now, now.addingTimeInterval(3 * 86_400)]
                var actualTimes: [Date]?
                var actualFirstValue: Double?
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

                    try await sut.inspection.inspect { view in
                        try view.find(button: "Pressure").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather }).actualView()
                        actualCounts.append(panel.forecast?.segments.flatMap(\.points).count ?? 0)
                        actualEnds.append(panel.interval.end)
                    }
                    for chip in ["Temperature", "Air"] {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            let panel = try view.find(ConditionTimelinePanel.self).actualView()
                            let points = panel.forecast?.segments.flatMap(\.points) ?? []
                            if chip == "Air" {
                                actualTimes = points.map(\.time)
                                actualFirstValue = points.first?.value
                            } else {
                                actualCounts.append(points.count)
                            }
                            actualEnds.append(panel.interval.end)
                        }
                    }
                }

                #expect(actualTimes == expectedTimes)
                #expect(actualFirstValue == expectedFirstValue)
                #expect(actualCounts == expectedCounts)
                #expect(actualEnds == expectedEnds)
            }
        }
    }

    // The air quality forecast fails, or hasn't answered yet, while the weather's has: the air
    // quality chart has no dashes and its axis ends at now, so it shows no stretch of the forecast's
    // time with nothing to read there, while the temperature's reaches three days on.
    @Test(arguments: [true, false])
    func anAirQualityForecastThatFailsOrHasNotAnsweredEndsItsChartAtNow(fails: Bool) async throws {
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
                let never = SingleValueSubject<[AirQualityReading]>()
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask<[AirQualityReading]> {
                        try? asked.send()
                        if fails {
                            throw AirQualityHistoryError.transportFailed
                        }
                        return try await never.execute()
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
                let expectedForecastPoints = 0
                let expectedEnds = [now.addingTimeInterval(3 * 86_400), now]
                let expectedChartEnd = now
                let expectedCaption = "US Air Quality Index, 0 to 500, higher is worse. Upright: migraines"
                var actualForecastPoints: Int?
                var actualEnds: [Date] = []
                var actualChartEnd: Date?
                var actualCaption: String?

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
                            try view.find(button: "Temperature").tap()
                            guard try view.find(ConditionTimelinePanel.self).actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualEnds.append(try view.find(ConditionTimelinePanel.self).actualView().interval.end)
                        try view.find(button: "Air").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let panel = try view.find(ConditionTimelinePanel.self).actualView()
                        actualForecastPoints = panel.forecast?.segments.flatMap(\.points).count
                        actualEnds.append(panel.interval.end)
                        actualChartEnd = try view.find(TimelineChart.self).actualView().span.domain.upperBound
                        actualCaption = try? view.find(text: expectedCaption).string()
                    }
                }

                #expect(actualForecastPoints == expectedForecastPoints)
                #expect(actualEnds == expectedEnds)
                #expect(actualChartEnd == expectedChartEnd)
                #expect(actualCaption == expectedCaption)
            }
        }
    }
}
