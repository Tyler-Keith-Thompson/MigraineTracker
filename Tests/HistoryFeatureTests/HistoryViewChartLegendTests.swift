import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import DesignSystem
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

// How to read each chart, which the button after its title shows and hides: a break in a line and the
// barometer's own. The pressure history and the log are the real ones, in memory; Health is a mock not
// asked yet, so no chart draws sleep or heart rate variability. The wall clock is a mock at Tuesday,
// December 15, 2026, 3:52 PM UTC.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewChartLegendTests {
    // Closed to start with; open, each thing drawn that needs explaining, in words VoiceOver reads, and
    // nothing else. A second tap closes it.
    @Test(arguments: ChartLegendScene.allCases.filter { !$0.expectedLines.isEmpty })
    func theButtonShowsWhatTheChartNeedsExplained(scene: ChartLegendScene) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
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
                try await Container.pressureHistoryStore().append(scene.readings).execute()
                var actualClosed: [String] = []
                var actualLines: [String] = []
                var actualHidden: [Bool] = []
                var actualOpen: [String] = []
                var actualClosedAgain: Bool?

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
                        try view.find(button: scene.chip).tap()
                    }
                    try await sut.inspection.inspect { view in
                        let button = try view.find(viewWithAccessibilityIdentifier: "chartLegendButton")
                        actualClosed = [
                            try button.accessibilityLabel().string(), try button.accessibilityValue().string(),
                            try button.accessibilityHint().string()
                        ]
                        #expect(throws: InspectionError.self) { try view.find(ChartLegend.self) }
                        try button.button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        let notes = try view.find(ChartLegend.self).findAll(InlineNote.self)
                        actualLines = try notes.map { try $0.find(ViewType.Text.self).string() }
                        actualHidden = notes.map { note in
                            // Whether it or anything around it keeps VoiceOver out.
                            (try? note.find(ViewType.ClassifiedView.self, relation: .parent) { (try? $0.accessibilityHidden()) == true }) != nil
                        }
                        let button = try view.find(viewWithAccessibilityIdentifier: "chartLegendButton")
                        actualOpen = [try button.accessibilityValue().string(), try button.accessibilityHint().string()]
                        try button.button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualClosedAgain = (try? view.find(ChartLegend.self)) == nil
                    }
                }

                #expect(actualClosed == ["How to read this chart", "Hidden", "Shows what the marks mean."])
                #expect(actualLines == scene.expectedLines)
                #expect(actualHidden.allSatisfy { !$0 })
                #expect(actualOpen == ["Shown", "Hides what the marks mean."])
                #expect(actualClosedAgain == true)
            }
        }
    }

    // Opened on another chart first, as the choice is kept: a chart with nothing to explain still shows neither.
    @Test(arguments: ChartLegendScene.allCases.filter(\.expectedLines.isEmpty))
    func aChartWithNothingToExplainHasNoButton(scene: ChartLegendScene) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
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
                try await Container.pressureHistoryStore().append(scene.readings).execute()
                var actualButton: Bool?
                var actualLegend: Bool?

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
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "chartLegendButton").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: scene.chip).tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualButton = (try? view.find(viewWithAccessibilityIdentifier: "chartLegendButton")) != nil
                        actualLegend = (try? view.find(ChartLegend.self)) != nil
                    }
                }

                #expect(actualButton == false)
                #expect(actualLegend == false)
            }
        }
    }

    @Test func theLegendStaysOpenFromChartToChartEachExplainingItsOwn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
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
                try await Container.pressureHistoryStore().append(ChartLegendScene.pressureWithAGap.readings).execute()
                var actual: [[String]] = []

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
                        try view.find(viewWithAccessibilityIdentifier: "chartLegendButton").button().tap()
                    }
                    for chip in ["Barometer", "Temperature"] {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            let notes = try view.find(ChartLegend.self).findAll(InlineNote.self)
                            actual.append(try notes.map { try $0.find(ViewType.Text.self).string() })
                        }
                    }
                }

                #expect(actual == [ChartLegendScene.barometerWithGaps.expectedLines, ChartLegendScene.temperatureWithAGap.expectedLines])
            }
        }
    }

    // The history's 60 days are 1,440 hours, so a point of All is a 3-hour average, and one of the month's 744
    // hours a 2-hour one. The day's and the week's are the hours themselves. VoiceOver, which the caption is
    // hidden from, hears the same first.
    @Test(arguments: [
        (HistoryPeriod.day, nil), (.week, nil), (.month, "2-hour averages"), (.all, "3-hour averages")
    ] as [(HistoryPeriod, String?)])
    func aSingleChartSaysWhatItsPointsAverage(period: HistoryPeriod, expectedAverages: String?) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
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
                let weather = (0 ..< 60 * 24).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_010, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        conditions: WeatherConditions(temperature: Measurement(value: 12, unit: .celsius), relativeHumidity: 55),
                        airQuality: AirQuality(usAirQualityIndex: 42)
                    )
                }
                try await Container.pressureHistoryStore().append(weather).execute()
                let averages = expectedAverages.map { ". \($0)" } ?? ""
                let spokenAverages = expectedAverages.map { "\($0). " } ?? ""
                let expectedCaptions = [
                    "Pressure in hPa\(averages)", "Temperature in °C\(averages)", "Relative humidity in %\(averages)",
                    "US Air Quality Index, 0 to 500, higher is worse\(averages)"
                ]
                let expectedSpoken = [
                    "\(spokenAverages)All at 1010 hectopascals. No migraines in this period.",
                    "\(spokenAverages)All at 12 degrees Celsius. No migraines in this period.",
                    "\(spokenAverages)All at 55 percent. No migraines in this period.",
                    "\(spokenAverages)All at 42, good. Higher is worse. No migraines in this period."
                ]
                var actualCaptions: [String] = []
                var actualSpoken: [String] = []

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
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: period)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try view.find(AllWeatherPanel.self).actualView().charts.period == period else {
                                throw InspectionError.notSupported("Another period")
                            }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    let charts = [
                        ("Pressure", "weatherTimeline"), ("Temperature", "temperatureTimeline"), ("Humidity", "humidityTimeline"),
                        ("Air", "airQualityTimeline")
                    ]
                    for (chip, identifier) in charts {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            actualCaptions.append(try view.find(InlineNote.self).find(ViewType.Text.self).string())
                            actualSpoken.append(try view.find(viewWithAccessibilityIdentifier: identifier).accessibilityValue().string())
                        }
                    }
                }

                #expect(actualCaptions == expectedCaptions)
                #expect(actualSpoken == expectedSpoken)
            }
        }
    }
}

/// A day of readings, the chart shown of it, and what its legend says.
enum ChartLegendScene: CaseIterable, Sendable {
    /// The weather's hours but two, on each chart that draws them.
    case pressureWithAGap, temperatureWithAGap, humidityWithAGap, airQualityWithAGap, allWeatherWithAGap
    /// Every hour of the weather's.
    case pressure, temperature, humidity, airQuality, allWeather
    /// The barometer's chart: ten minutes in a row, read once an hour, and ten minutes in a row on two
    /// devices or at two places.
    case barometer, barometerWithGaps, barometerOnTwoDevices, barometerAtTwoPlaces
    /// All weather with the barometer moving differently from the weather, each hour or all but one.
    case allWeatherWithTheBarometer, allWeatherWithABrokenBarometer
    /// The same with both the weather and the barometer broken.
    case allWeatherWithBothBroken

    var chip: String {
        switch self {
        case .pressureWithAGap, .pressure: "Pressure"
        case .temperatureWithAGap, .temperature: "Temperature"
        case .humidityWithAGap, .humidity: "Humidity"
        case .airQualityWithAGap, .airQuality: "Air"
        case .barometer, .barometerWithGaps, .barometerOnTwoDevices, .barometerAtTwoPlaces: "Barometer"
        case .allWeatherWithAGap, .allWeather, .allWeatherWithTheBarometer, .allWeatherWithABrokenBarometer, .allWeatherWithBothBroken:
            "All weather"
        }
    }

    var expectedLines: [String] {
        let gap = "Gap: nothing was recorded then."
        let height = ["Barometer: pressure where it is, lower higher up.", "The weather's pressure is corrected to sea level."]
        let beside = [
            "Barometer: shown as it moved unlike the weather.",
            "Lined up with pressure. Real reading: in the key."
        ]
        let barometerGap = "Barometer gap: no readings, another device or place."
        return switch self {
        case .pressureWithAGap, .temperatureWithAGap, .humidityWithAGap, .airQualityWithAGap, .allWeatherWithAGap: [gap]
        case .pressure, .temperature, .humidity, .airQuality, .allWeather: []
        case .barometer: height
        case .barometerWithGaps, .barometerOnTwoDevices, .barometerAtTwoPlaces:
            height + ["Gap: no readings, another device or place."]
        case .allWeatherWithTheBarometer: beside
        case .allWeatherWithABrokenBarometer: beside + [barometerGap]
        case .allWeatherWithBothBroken: [gap] + beside + [barometerGap]
        }
    }

    /// The weather by the hour from 4:00 PM on December 14, less the hours missing, and the barometer's. The
    /// weather's has no place, so no forecast is read.
    var readings: [PressureReading] {
        let fourPM = Date(timeIntervalSince1970: 1_797_264_000)
        let home = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
        let hours = (0 ..< 24).filter { !missingHours.contains($0) }
        let weather = hours.map { (hour: Int) -> PressureReading in
            PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: fourPM + Double(hour) * 3_600,
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: 12, unit: .celsius), relativeHumidity: 55),
                airQuality: AirQuality(usAirQualityIndex: 42)
            )
        }
        return weather + barometer(from: fourPM, at: home)
    }

    private var missingHours: [Int] {
        switch self {
        case .pressureWithAGap, .temperatureWithAGap, .humidityWithAGap, .airQualityWithAGap, .allWeatherWithAGap, .allWeatherWithBothBroken: [3, 4]
        default: []
        }
    }

    /// The barometer 20 hPa under the weather, and 27 from 7:00 AM to noon where it moves differently.
    private func barometer(from start: Date, at home: BarometerService::Coordinate) -> [PressureReading] {
        func reading(
            _ pressure: Double, at time: Date, place: BarometerService::Coordinate? = nil, on family: DeviceFamily = .iPhone
        ) -> PressureReading {
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals), timestamp: time, source: .barometer,
                location: place ?? home, deviceFamily: family
            )
        }
        switch self {
        case .barometer, .barometerOnTwoDevices, .barometerAtTwoPlaces:
            let away = BarometerService::Coordinate(latitude: 39.9, longitude: -104.99)
            return (0 ..< 10).map { (index: Int) -> PressureReading in
                let isLater = index >= 5
                return reading(
                    990, at: start + Double(index) * 60, place: self == .barometerAtTwoPlaces && isLater ? away : home,
                    on: self == .barometerOnTwoDevices && isLater ? .iPad : .iPhone
                )
            }
        default:
            let departs = [.allWeatherWithTheBarometer, .allWeatherWithABrokenBarometer, .allWeatherWithBothBroken].contains(self)
            let skipped = [.allWeatherWithABrokenBarometer, .allWeatherWithBothBroken].contains(self) ? 10 : nil
            return (0 ..< 24).filter { $0 != skipped }.map { (hour: Int) -> PressureReading in
                reading(departs && (15 ..< 20).contains(hour) ? 983 : 990, at: start + Double(hour) * 3_600 + 60)
            }
        }
    }
}
