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

// The same afternoon as HistoryViewAllWeatherTests: hourly weather from 9:52 AM to 3:52 PM on December 15,
// 2026, UTC, then the forecast, and a migraine at 3:30 PM. SwiftUI draws an equatable view again only when it
// isn't equal to the last, and the lines and averages are worked out again only for other inputs
// (RememberedTests), so equal ones at rest and at a moment are what leaves the chart alone under a finger.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewScrubRedrawTests {
    @Test func aMomentSelectedOnAllWeatherLeavesItsLinesAveragesAndChartAsTheyWere() async throws {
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
                given(unitPreference).unit.willReturn(PressureUnit.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(TemperatureUnit.celsius)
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
                var inputsAtRest: AllWeatherDrawing.Inputs?
                var inputsAtTheMoment: AllWeatherDrawing.Inputs?
                var chartAtRest: OverlaidChartMarks?
                var chartAtTheMoment: OverlaidChartMarks?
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
                        inputsAtRest = try view.find(AllWeatherPanel.self).actualView().inputs
                        chartAtRest = try view.find(OverlaidChartMarks.self).actualView()
                        try view.find(OverlaidChart.self).actualView().scrub(.drag(onePM.addingTimeInterval(1_200)))
                    }
                    try await sut.inspection.inspect { view in
                        inputsAtTheMoment = try view.find(AllWeatherPanel.self).actualView().inputs
                        chartAtTheMoment = try view.find(OverlaidChartMarks.self).actualView()
                        actualSelected = try view.find(OverlaidChart.self).actualView().selected?.interval.start
                    }
                }

                #expect(actualSelected == onePM)
                #expect(inputsAtRest != nil)
                #expect(inputsAtTheMoment == inputsAtRest)
                #expect(chartAtRest?.content.lines.isEmpty == false)
                #expect(chartAtTheMoment == chartAtRest)
            }
        }
    }

    @Test func aMomentSelectedOnThePressureLeavesItsChartAsItWas() async throws {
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
                given(unitPreference).unit.willReturn(PressureUnit.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(TemperatureUnit.celsius)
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
                var chartAtRest: TimelineChartMarks?
                var chartAtTheMoment: TimelineChartMarks?
                var actualSelected: Date?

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                            let chart = try view.find(TimelineChart.self).actualView()
                            guard !chart.forecast.isEmpty, !chart.marks.marked.isEmpty else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        chartAtRest = try view.find(TimelineChartMarks.self).actualView()
                        // As a finger on the chart does, through the binding the chart was first given.
                        chartAtRest?.selection.wrappedValue = onePM.addingTimeInterval(1_200)
                    }
                    try await sut.inspection.inspect { view in
                        chartAtTheMoment = try view.find(TimelineChartMarks.self).actualView()
                        actualSelected = try view.find(TimelineChart.self).actualView().selected?.interval.start
                    }
                }

                #expect(actualSelected == onePM)
                #expect(chartAtRest?.content.segments.isEmpty == false)
                #expect(chartAtTheMoment == chartAtRest)
            }
        }
    }
}
