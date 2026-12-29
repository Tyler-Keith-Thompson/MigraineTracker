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

// The barometer on the chart of all the weather. The pressure history and the log are the real ones, in
// memory; Health is a mock not asked yet. The wall clock is a mock at Tuesday, December 15, 2026, 3:52 PM
// UTC. The history holds a day of hours from 4:00 PM on the 14th: the weather at 1020 hPa, and at 1010 from
// 4:00 AM, and the phone's barometer 20 hPa under it; where it moves differently, 27 from 7:00 AM to noon.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewAllWeatherBarometerTests {
    @Test func aBarometerThatFollowsTheWeatherIsNowhereOnTheChart() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let fourPM = Date(timeIntervalSince1970: 1_797_264_000)
                let readings = (0 ..< 24).flatMap { (hour: Int) -> [PressureReading] in
                    let time = fourPM + Double(hour) * 3_600
                    return [
                        PressureReading(
                            pressure: Measurement(value: hour < 12 ? 1_020 : 1_010, unit: .hectopascals),
                            timestamp: time,
                            source: .weather,
                            conditions: WeatherConditions(temperature: Measurement(value: 12, unit: .celsius), relativeHumidity: 55),
                            airQuality: AirQuality(usAirQualityIndex: 42)
                        ),
                        PressureReading(
                            pressure: Measurement(value: (hour < 11 ? 1_020 : hour == 11 ? 1_015 : 1_010) - 20, unit: .hectopascals),
                            timestamp: time + 60, source: .barometer
                        )
                    ]
                }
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
                try await Container.pressureHistoryStore().append(readings).execute()
                var actualKeys: [OverlaidSeries] = []
                var actualDrawn: [OverlaidSeries] = []
                var actualLines: [OverlaidSeries] = []
                var actualSpoken = ""
                var actualGraph: [String] = []
                var hasReadings: Bool?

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "pressureKey")
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await sut.inspection.inspect { view in
                        actualKeys = try view.find(SeriesKey.self).actualView().entries.map(\.series)
                        let chart = try view.find(OverlaidChart.self).actualView()
                        actualDrawn = chart.plot.drawn
                        actualLines = chart.content.lines.map(\.series)
                        actualSpoken = chart.spoken
                        actualGraph = chart.audioGraph.graph.series.map(\.name)
                        hasReadings = try view.find(AllWeatherPanel.self).actualView().charts.barometerTimeline.segments.isEmpty == false
                    }
                }

                let expected: [OverlaidSeries] = [
                    .weather(.pressure), .weather(.temperature), .weather(.humidity), .weather(.airQuality)
                ]
                #expect(hasReadings == true)
                #expect(actualKeys == expected)
                #expect(actualDrawn == expected)
                #expect(actualLines == expected)
                #expect(!actualSpoken.localizedCaseInsensitiveContains("barometer"))
                #expect(!actualGraph.contains("Phone barometer pressure"))
            }
        }
    }

    // Its entry follows the pressure's, with what the barometer read rather than where its line stands. Held at
    // 9:00 AM, 983 hPa under the weather's 1010; brought forward, its own lowest and highest reading.
    @Test func aBarometerThatMovesDifferentlyHasALineAnEntryAndWords() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let fourPM = Date(timeIntervalSince1970: 1_797_264_000)
                let readings = (0 ..< 24).flatMap { (hour: Int) -> [PressureReading] in
                    let time = fourPM + Double(hour) * 3_600
                    return [
                        PressureReading(
                            pressure: Measurement(value: hour < 12 ? 1_020 : 1_010, unit: .hectopascals),
                            timestamp: time,
                            source: .weather,
                            conditions: WeatherConditions(temperature: Measurement(value: 12, unit: .celsius), relativeHumidity: 55),
                            airQuality: AirQuality(usAirQualityIndex: 42)
                        ),
                        PressureReading(
                            pressure: Measurement(
                                value: (hour < 11 ? 1_020 : hour == 11 ? 1_015 : 1_010) - ((15 ..< 20).contains(hour) ? 27 : 20),
                                unit: .hectopascals
                            ),
                            timestamp: time + 60, source: .barometer
                        )
                    ]
                }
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
                try await Container.pressureHistoryStore().append(readings).execute()
                let nineAM = Date(timeIntervalSince1970: 1_797_325_200)
                var actualKeys: [SeriesKey.Entry] = []
                var actualHeld: SeriesKey.Entry?
                var actualChart: OverlaidChart?
                var actualHeldChart: OverlaidChart?
                var actualForward: OverlaidChart?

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "pressureKey")
                            _ = try view.find(viewWithAccessibilityIdentifier: "yourLog")
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await sut.inspection.inspect { view in
                        actualKeys = try view.find(SeriesKey.self).actualView().entries
                        let chart = try view.find(OverlaidChart.self).actualView()
                        actualChart = chart
                        chart.scrub(.drag(nineAM))
                        chart.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualHeld = try view.find(SeriesKey.self).actualView().entries.first { $0.series == .barometer }
                        actualHeldChart = try view.find(OverlaidChart.self).actualView()
                        try view.find(viewWithAccessibilityIdentifier: "barometerKey").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualForward = try view.find(OverlaidChart.self).actualView()
                    }
                }

                #expect(actualKeys.map(\.series.title) == ["Pressure", "Barometer", "Temperature", "Humidity", "Air quality"])
                #expect(actualKeys.dropFirst().first == SeriesKey.Entry(
                    series: .barometer, value: "990 hPa", time: nil,
                    spoken: "Latest 990 hectopascals. It moved differently from the weather.", isDrawn: true
                ))
                #expect(actualHeld == SeriesKey.Entry(
                    series: .barometer, value: "983 hPa", time: nil, spoken: "Phone barometer pressure 983 hectopascals.", isDrawn: true
                ))
                #expect(actualChart?.spoken.contains(
                    "Phone barometer pressure 990 hectopascals. It moved differently from the weather."
                ) == true)
                #expect(actualHeldChart?.spoken.contains(
                    "Weather sea-level pressure 1010 hectopascals. Phone barometer pressure 983 hectopascals."
                ) == true)
                let graph = actualChart?.audioGraph.graph
                #expect(graph?.series.first { $0.name == "Phone barometer pressure" }?.points.map(\.spoken).last == "990 hectopascals")
                #expect(graph?.summary.contains("Phone barometer pressure: Latest 990 hectopascals.") == true)
                #expect(actualForward?.forward == [.barometer])
                #expect(actualForward?.extremes == OverlaidChartOverlay.Extremes(low: "Low 983 hPa", high: "High 1000 hPa"))
                // A moment leaves the chart itself alone, which SwiftUI draws again only for other content.
                #expect(actualHeldChart?.content == actualChart?.content)
            }
        }
    }
}
