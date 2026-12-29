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
import PressureTimelineModule
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// What the words under each chart's title call the forecast and the marks of logged entries, both of
// which are dashed. The pressure history and the log are the real ones, in memory; the wall clock is a
// mock at Tuesday, December 15, 2026, 3:52 PM UTC. Seven hours of weather, an entry at 3:30 PM, and a
// forecast of the weather and the air from 3:00 PM on.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewCaptionTests {
    // "Dashed" is the forecast's word alone, and every chart, All weather too, calls the marks "Upright".
    @Test(arguments: [
        (PainKind.migraine, "Upright: migraines", "Upright: migraines."),
        (.headache, "Upright: pain you logged, by the key below the charts", "Upright: pain.")
    ])
    func theCaptionsCallTheForecastDashedAndTheMarksUpright(kind: PainKind, marks: String, shortMarks: String) async throws {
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
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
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
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600), kind: kind)).execute()
                let expectedCaptions = [
                    "Pressure in hPa. Dashed: the forecast. \(marks)",
                    "Temperature in °F. Dashed: the forecast. \(marks)",
                    "Relative humidity in %. Dashed: the forecast. \(marks)",
                    "US Air Quality Index, 0 to 500, higher is worse. Dashed: the forecast. \(marks)",
                    "Each line spans its low to high. \(shortMarks)"
                ]
                var actualCaptions: [String] = []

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

                    for (chip, caption) in zip(["Pressure", "Temperature", "Humidity", "Air", "All weather"], expectedCaptions) {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            if (try? view.find(text: caption)) != nil { actualCaptions.append(caption) }
                        }
                    }
                }

                #expect(actualCaptions == expectedCaptions)
            }
        }
    }
}
