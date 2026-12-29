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

// "All readings" and the chart of all the weather, which shows every value itself. The pressure history
// and the log are the real ones, in memory; Health is a mock not asked yet. The wall clock is a mock at
// Tuesday, December 15, 2026, 3:52 PM UTC, and the weather holds 2:00 PM and 3:00 PM.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewAllWeatherReadingsTests {
    // Opened on the humidity's chart, it is still open there on the way back.
    @Test func allReadingsOpenedOnAnotherChartStaysOutOfAllTheWeathersCallout() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let weather = [
                    PressureReading(
                        pressure: Measurement(value: 1_010, unit: .hectopascals),
                        timestamp: twoPM,
                        source: .weather,
                        conditions: WeatherConditions(temperature: Measurement(value: 12, unit: .celsius), relativeHumidity: 55),
                        airQuality: AirQuality(usAirQualityIndex: 42)
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_011, unit: .hectopascals),
                        timestamp: twoPM + 3_600,
                        source: .weather,
                        conditions: WeatherConditions(temperature: Measurement(value: 13, unit: .celsius), relativeHumidity: 50),
                        airQuality: AirQuality(usAirQualityIndex: 51)
                    )
                ]
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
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
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                Container.barometerService.register { barometerService }
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                var actualOnHumidity: Bool?
                var actualCallout: Bool?
                var actualOnAllWeather: Bool?
                var actualBackOnHumidity: Bool?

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
                            try view.find(button: "Humidity").tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "humidityTimeline")
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await sut.inspection.inspect { view in
                        let panel = try view.find(ConditionTimelinePanel.self).actualView()
                        panel.scrub(.drag(twoPM))
                        panel.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "allReadings").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualOnHumidity = (try? view.find(viewWithAccessibilityIdentifier: "allReadingsList")) != nil
                        try view.find(button: "All weather").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(OverlaidChart.self).actualView()
                        chart.scrub(.drag(twoPM))
                        chart.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualCallout = (try? view.find(MomentCallout.self)) != nil
                        actualOnAllWeather = (try? view.find(viewWithAccessibilityIdentifier: "allReadingsList")) != nil
                        try view.find(button: "Humidity").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let panel = try view.find(ConditionTimelinePanel.self).actualView()
                        panel.scrub(.drag(twoPM))
                        panel.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualBackOnHumidity = (try? view.find(viewWithAccessibilityIdentifier: "allReadingsList")) != nil
                    }
                }

                #expect(actualOnHumidity == true)
                #expect(actualCallout == true)
                #expect(actualOnAllWeather == false)
                #expect(actualBackOnHumidity == true)
            }
        }
    }
}
