import Afluent
import AfluentTesting
import AirQualityHistory
import BarometerService
import Clocks
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import PressureHistory
import PressureUnits
import SwiftUI
import Testing
import UIKit
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// Anything in a screen's column that can't be as narrow as the screen widens the ScrollView around it, and
// with it each row of chips, which then holds all its chips, so it has nothing to slide while its ends
// are off the screen. UIKit's scroll views are read, as SwiftUI's own frames don't say what a row holds. At
// 320 points, an iPhone with a larger display zoom, and 375, an iPhone SE, and at text sizes on either
// side of the accessibility ones, where the layouts change. The standard size comes first: the
// back button's arrow keeps the size of the first log this process pushes, and the log's snapshots at the
// largest size were recorded with the standard one's.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded by a
// minute.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HistoryColumnWidthTests {
    @Test(
        "History, its rows of chips and its log are never wider than the screen, so a row's last chip slides into it",
        arguments: [DynamicTypeSize.large, .xxLarge, .xxxLarge, .accessibility1]
    )
    func nothingIsWiderThanTheScreen(textSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            // Tuesday, December 15, 2026, 3:52 PM UTC.
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            // Five kinds of pain, one a day, so the kinds have a row of their own.
            let otherKind = PainKind.other(name: try PainName("Pain behind the left eye after flying"))
            let entries = [PainKind.headache, .backPain, .jointPain(.knees), otherKind, .migraine].enumerated().map { index, kind in
                MigraineEntry(start: now.addingTimeInterval(Double(index - 5) * 86_400), kind: kind)
            }
            let asked = SingleValueSubject<Void>()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in
                DeferredTask {
                    try? asked.send()
                    return entries
                }.eraseToAnyUnitOfWork()
            }
            let weather = (-168 ... 0).map { (hour: Int) -> PressureReading in
                let day: Double = cos(Double(hour) * .pi / 12)
                return PressureReading(
                    pressure: Measurement(value: 1_012 + 8 * cos(Double(hour) / 14), unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: 8 + 5 * day, unit: .celsius), relativeHumidity: 62 - 16 * day
                    ),
                    airQuality: AirQuality(pm25: 10, usAirQualityIndex: 52 + 24 * day)
                )
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).entries(in: .any).willProduce { interval in
                DeferredTask { weather.filter { interval.contains($0.timestamp) }.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork()
            }
            // A night of sleep and a heart rate variability a day, for the marks All weather draws and explains.
            let midnight = Date(timeIntervalSince1970: 1_797_292_800)
            let nights = (-40 ... 0).map { midnight.addingTimeInterval(Double($0) * 86_400) }
            let samples = HealthSamples([
                .sleep: nights.map { HealthSample(start: $0, end: $0.addingTimeInterval(7 * 3_600), value: 1) },
                .heartRateVariability: nights.map { HealthSample(start: $0, end: $0.addingTimeInterval(3_600), value: 48) }
            ])
            let healthService = MockHealthService()
            given(healthService)
                .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                .healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { samples }.eraseToAnyUnitOfWork() }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.migraineLogStore.register { migraineLog }
            Container.migraineLogClock.register { clock }
            Container.pressureHistoryStore.register { historyStore }
            Container.healthService.register { healthService }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.airQualityForecastService.register { MockAirQualityForecastService() }
            Container.barometerService.register { barometerService }
            Container.mainPainKindPreference.register { mainKind }
            Container.pressureUnitPreference.register { unitPreference }
            Container.temperatureUnitPreference.register { temperaturePreference }
            Container.announcementService.useProduction()

            let sut = HistoryView(optionalFeatures: [.allWeatherChart])
            // The polls below run off the main actor, so they hold the inspection rather than the view.
            let inspection = sut.inspection
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(textSize)
            window.traitOverrides.userInterfaceStyle = .light
            window.frame = CGRect(x: 0, y: 0, width: 375, height: textSize.isAccessibilitySize ? 6_000 : 1_200)
            window.rootViewController = UIHostingController(
                rootView: sut
                    .environment(\.colorScheme, .light)
                    .environment(\.dynamicTypeSize, textSize)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .transaction { transaction in
                        transaction.animation = nil
                        transaction.disablesAnimations = true
                    }
            )
            window.isHidden = false
            defer { window.isHidden = true }
            // The log is pushed from its row; UIKit's animations off, so the push lands at once.
            UIView.setAnimationsEnabled(false)
            defer { UIView.setAnimationsEnabled(true) }
            // Once the screen is up and reads the log, as an inspection asked for before never comes back.
            try await asked.execute()
            // What the screen shows, one after the other: all the weather with its marks explained, then
            // the log with the toggles for what came before an entry open.
            let steps = [
                (tapped: "healthLegendButton", shown: "healthLegend"), (tapped: "yourLog", shown: "editTriggers"),
                (tapped: "editTriggers", shown: "triggerPicker")
            ]
            for step in steps {
                try await wait(
                    until: (try? await inspection.inspect { _ = try $0.find(viewWithAccessibilityIdentifier: step.tapped) }) != nil,
                    timeout: .seconds(60)
                )
                // Once, as a second tap would close what the first opened.
                try await inspection.inspect { try $0.find(viewWithAccessibilityIdentifier: step.tapped).button().tap() }
                try await wait(
                    until: (try? await inspection.inspect { _ = try $0.find(viewWithAccessibilityIdentifier: step.shown) }) != nil,
                    timeout: .seconds(60)
                )
                for width: CGFloat in [320, 375] {
                    window.frame.size.width = width
                    window.layoutIfNeeded()

                    var views: [UIView] = [window]
                    var scrollViews: [UIScrollView] = []
                    while let view = views.popLast() {
                        if let scrollView = view as? UIScrollView { scrollViews.append(scrollView) }
                        views += view.subviews
                    }
                    #expect(!scrollViews.isEmpty)
                    // Widths rounded up to a pixel add up to less than a point.
                    let tooWide = scrollViews.map(\.bounds.width).filter { $0 >= width + 1 }
                    #expect(tooWide.isEmpty, "\(step.shown) at \(width) points")
                }
            }
        }
    }
}
