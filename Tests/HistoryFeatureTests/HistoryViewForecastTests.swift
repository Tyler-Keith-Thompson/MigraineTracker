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

// The forecast on the weather's line. The pressure history and the log are the real ones, in
// memory. The wall clock is a mock at Tuesday, December 15, 2026, 3:52 PM UTC, and the screen writes
// times in UTC for en_US. Six hours of the weather, one reading an hour from 9:52 to 14:52 at
// Denver's place, so the line's last point is 2:00 PM; the barometer's last half hour; a migraine at
// 3:30 PM. The forecast, read through the mocked service, holds every hour from 3:00 PM for four
// days, 1009 hPa at 3:00 PM and 1 hPa lower each hour on; the hour holding now is the past's, so
// the screen draws it from 4:00 PM. The charts are read apart from the list,
// and the forecast after the charts, so the test inspects until each shows.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewForecastTests {
    // A week, the screen's first period, looks three days ahead: the dashes go from 4:00 PM, the hour
    // after the one holding now (the line's last is 2:00 PM, but 3:00 PM's hour holds 3:52 PM and is
    // the past's), to 3:00 PM on Friday, the last hour starting before 3:52 PM then, and the
    // pressure's axis reaches there; every other chart, with no forecast of its own here (the
    // readings carry no conditions or air), ends at now.
    @Test func aWeeksWeatherLineGoesOnAsTheForecastForThreeDays() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place
                    )
                }
                let barometer = (1 ... 30).map { (minute: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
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
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                Container.weatherForecastService.register { forecastService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let expectedTimes = (1 ... 72).map { threePM.addingTimeInterval(Double($0) * 3_600) }
                let expectedEnd = now.addingTimeInterval(3 * 86_400)
                var actualTimes: [Date]?
                var actualEnds: [Date]?
                var actualBarometerForecast: PressureTimeline?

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
                        actualTimes = try panel.actualView().forecast?.segments.flatMap(\.points).map(\.time)
                    }
                    var ends: [Date] = []
                    for chip in ["Pressure", "Barometer", "Temperature", "Humidity", "Air"] {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            ends += try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().interval.end }
                                + view.findAll(ConditionTimelinePanel.self).map { try $0.actualView().interval.end }
                            if chip == "Barometer" {
                                actualBarometerForecast = try view.find(PressureTimelinePanel.self).actualView().forecast
                            }
                        }
                    }
                    actualEnds = ends
                }

                #expect(actualTimes == expectedTimes)
                #expect(actualEnds == [expectedEnd] + Array(repeating: now, count: 4))
                #expect(actualBarometerForecast == nil)
                verify(forecastService).hourlyForecast(at: .value(place), from: .value(now)).called(.once)
            }
        }
    }

    // A day looks one day ahead: from 4:00 PM, the hour after the one holding now, to 3:00 PM tomorrow.
    @Test func aDaysWeatherLineGoesOnAsTheForecastForADay() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place
                    )
                }
                let barometer = (1 ... 30).map { (minute: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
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
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                Container.weatherForecastService.register { forecastService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let expectedTimes = (1 ... 24).map { threePM.addingTimeInterval(Double($0) * 3_600) }
                let expectedEnd = now.addingTimeInterval(86_400)
                var actualTimes: [Date]?
                var actualEnd: Date?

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
                            let panels = view.findAll(PressureTimelinePanel.self)
                            let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                            guard try panel.actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.day)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let panels = view.findAll(PressureTimelinePanel.self)
                            let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                            guard try panel.actualView().period == .day, try panel.actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No day's forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        actualTimes = try panel.actualView().forecast?.segments.flatMap(\.points).map(\.time)
                        actualEnd = try panel.actualView().interval.end
                    }
                }

                #expect(actualTimes == expectedTimes)
                #expect(actualEnd == expectedEnd)
            }
        }
    }

    // A month shows no forecast, and asks for none: the week's read, when the screen appears, is the
    // only one.
    @Test func aMonthShowsNoForecast() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place
                    )
                }
                let barometer = (1 ... 30).map { (minute: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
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
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                Container.weatherForecastService.register { forecastService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                var actualForecastPoints: Int?
                var actualEnd: Date?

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
                            let panels = view.findAll(PressureTimelinePanel.self)
                            let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                            guard try panel.actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.month)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let panels = view.findAll(PressureTimelinePanel.self)
                            let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                            guard try panel.actualView().period == .month else {
                                throw InspectionError.notSupported("Not a month yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        actualForecastPoints = try panel.actualView().forecast?.segments.flatMap(\.points).count
                        actualEnd = try panel.actualView().interval.end
                    }
                }

                #expect(actualForecastPoints == 0)
                #expect(actualEnd == now)
                verify(forecastService).hourlyForecast(at: .any, from: .any).called(.once)
            }
        }
    }

    // 6:00 PM, two hours into the forecast: the weather's row shows the forecast's 1006 hPa, written
    // as the forecast's, and its change from the weather's 1009 at 3:00 PM, the hour in progress; no
    // migraine can be added there, so the button is gone, and VoiceOver hears the forecast named,
    // the conditions' too, which this forecast carries none of.
    @Test func aMomentInTheForecastShowsTheForecastsPressureAndOffersNoMigraine() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                // The hour in progress too, as the fill keeps it: 3:00 PM's 1009 hPa, which the forecast's
                // first hours change from.
                let weather = (0 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place
                    )
                }
                let barometer = (1 ... 30).map { (minute: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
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
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                Container.weatherForecastService.register { forecastService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let sixPM = Date(timeIntervalSince1970: 1_797_357_600)
                // The weather's chart's value is the forecast's, then, opened by "All readings", every
                // other one; no "Add a migraine here" at a moment still to come.
                let expected = [
                    "Dec 15, 6:00\u{2009}–\u{2009}7:00\u{202F}PM",
                    "Forecast: 1006 hPa", "-3.0 hPa in 3 h",
                    "No migraine started",
                    "Your phone's barometer", "No reading", "— in 3 h",
                    "Temperature", "No reading", "Humidity", "No reading", "Air quality", "No reading",
                    "All readings"
                ]
                let expectedSpoken = "December 15, 2026, 6:00\u{2009}–\u{2009}7:00\u{202F}PM. "
                    + "Forecast sea-level pressure 1006 hectopascals, change over 3 hours -3.0 hectopascals. "
                    + "Phone barometer pressure, no reading. Forecast temperature, no reading. Forecast relative humidity, no reading. "
                    + "Forecast US Air Quality Index, no reading. No migraine started."
                var actual: [String]?
                var actualSpoken: String?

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
                        try panel.actualView().scrub(.drag(sixPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "allReadings").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actual = try view.find(MomentCallout.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actualSpoken = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline").accessibilityValue().string()
                    }
                }

                #expect(actual == expected)
                #expect(actualSpoken == expectedSpoken)
            }
        }
    }

    // The fill hasn't run for a while: the weather's line stops at 12:00 PM, now is 3:40 PM, and the
    // forecast answers from 3:00 PM. The hour holding now is the past's, so the dashes start at
    // 4:00 PM, and 3:00 PM's moment reads as the past: no forecast in the weather's row, and a
    // migraine can be added there.
    @Test func aWeatherLineStoppingHoursAgoLeavesTheHourHoldingNowToThePastWhereAMigraineCanBeAdded() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                let noon = Date(timeIntervalSince1970: 1_797_336_000)
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (0 ... 5).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_010 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: noon.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place
                    )
                }
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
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
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                Container.weatherForecastService.register { forecastService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                let expectedFirstForecastHour = threePM.addingTimeInterval(3_600)
                // The weather's chart's own value, under the callout's time.
                let expectedWeatherRow = "No reading"
                var actualFirstForecastHour: Date?
                var actualWeatherRow: String?
                var addOffered = false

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
                            let panels = view.findAll(PressureTimelinePanel.self)
                            guard let panel = try panels.first(where: { try $0.actualView().timeline.source == .weather }),
                                  try panel.actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        actualFirstForecastHour = try panel.actualView().forecast?.segments.first?.points.first?.time
                        try panel.actualView().scrub(.drag(threePM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        let texts = try view.find(MomentCallout.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actualWeatherRow = texts.dropFirst().first
                        addOffered = (try? view.find(viewWithAccessibilityIdentifier: "addMigraine")) != nil
                    }
                }

                #expect(actualFirstForecastHour == expectedFirstForecastHour)
                #expect(actualWeatherRow == expectedWeatherRow)
                #expect(addOffered)
            }
        }
    }

    // The week's line stops at 2:00 PM, with no dashes after it, and the axis at now.
    @Test(arguments: [WeatherHistoryError.transportFailed, .unavailable, .rejected, .malformedResponse])
    func aForecastThatCanNotBeReadDrawsNoDashedLine(error: WeatherHistoryError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place
                    )
                }
                let barometer = (1 ... 30).map { (minute: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let asked = SingleValueSubject<Void>()
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask<WeatherForecast> {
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
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                Container.weatherForecastService.register { forecastService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                var actualForecastPoints: Int?
                var actualEnd: Date?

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
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        actualForecastPoints = try panel.actualView().forecast?.segments.flatMap(\.points).count
                        actualEnd = try panel.actualView().interval.end
                    }
                }

                #expect(actualForecastPoints == 0)
                #expect(actualEnd == now)
            }
        }
    }

    // The forecast never answers: after ten seconds by the screen's clock the read is given up, its
    // request cancelled, and the line stops where the history does.
    @Test func aForecastThatDoesNotAnswerWithinTenSecondsIsGivenUpAndDrawsNoDashedLine() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place
                    )
                }
                let barometer = (1 ... 30).map { (minute: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let asked = SingleValueSubject<Void>()
                let cancelled = SingleValueSubject<Void>()
                let never = SingleValueSubject<WeatherForecast>()
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask<WeatherForecast> {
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
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                Container.weatherForecastService.register { forecastService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                var actualForecastPoints: Int?
                var actualEnd: Date?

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
                    // The timeout's sleep is registered on the clock once the read waits on it.
                    try await wait(until: (try? await testClock.checkSuspension()) == nil, timeout: .seconds(5))

                    await testClock.advance(by: .seconds(10))

                    try await cancelled.execute()
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        actualForecastPoints = try panel.actualView().forecast?.segments.flatMap(\.points).count
                        actualEnd = try panel.actualView().interval.end
                    }
                }

                #expect(actualForecastPoints == 0)
                #expect(actualEnd == now)
            }
        }
    }

    // Weather readings kept before readings carried their place: the forecast isn't asked for.
    @Test func weatherReadingsWithNoPlaceReadNoForecastAndDrawNoDashedLine() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: nil
                    )
                }
                let barometer = (1 ... 30).map { (minute: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let forecastService = MockWeatherForecastService()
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
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                Container.weatherForecastService.register { forecastService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                var actualForecastPoints: Int?
                var actualEnd: Date?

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
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        actualForecastPoints = try panel.actualView().forecast?.segments.flatMap(\.points).count
                        actualEnd = try panel.actualView().interval.end
                    }
                }

                #expect(actualForecastPoints == 0)
                #expect(actualEnd == now)
                verify(forecastService).hourlyForecast(at: .any, from: .any).called(.never)
            }
        }
    }

    // Once the dashes show, the history holds what it held before: the weather's and the barometer's
    // readings, and no reading of the forecast, past now or before it.
    @Test func theForecastShownIsNeverKeptInTheHistory() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place
                    )
                }
                let barometer = (1 ... 30).map { (minute: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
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
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                }
                Container.airQualityForecastService.register { airQualityService }
                Container.weatherForecastService.register { forecastService }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let span = DateInterval(start: now.addingTimeInterval(-7 * 86_400), end: now.addingTimeInterval(5 * 86_400))
                let expectedCount = weather.count + barometer.count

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
                            let panels = view.findAll(PressureTimelinePanel.self)
                            let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                            guard try panel.actualView().forecast?.segments.isEmpty == false else {
                                throw InspectionError.notSupported("No forecast yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }

                let actual = try await Container.pressureHistoryStore().entries(in: span).execute()
                #expect(actual.count == expectedCount)
                #expect(!actual.contains { $0.reading.source == .forecast })
            }
        }
    }
}
