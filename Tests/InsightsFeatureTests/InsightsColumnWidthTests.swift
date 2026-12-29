import Afluent
import AfluentTesting
import Announcements
import BarometerService
import CalendarService
import Clocks
import DependencyInjection
import Foundation
import HealthService
import Hunches
import MigraineLog
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SummaryWriting
import SwiftUI
import Testing
import TrainingSetModule
import UIKit
import ViewInspector
import WeatherHistory
@testable import InsightsFeature

// Anything in the screen's column that can't be as narrow as the screen widens the ScrollView around it,
// which then stands centered past both edges with all it holds. UIKit's scroll views are read, as
// SwiftUI's own frames don't say what holds them. At 320 points, an iPhone with a larger display zoom, and
// 375, an iPhone SE, and at text sizes on either side of the accessibility ones, where the layouts change.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded by a
// minute.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct InsightsColumnWidthTests {
    @Test(
        "Insights is never wider than the screen, its cards, its hunches and the builder open on one included",
        arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility3, .accessibility5]
    )
    func nothingIsWiderThanTheScreen(textSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            // Tuesday, December 15, 2026, 3:52 PM UTC.
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            // Two kinds of pain, so the kinds have a row of chips.
            let entries = [
                MigraineEntry(start: now.addingTimeInterval(-3 * 86_400)), MigraineEntry(start: now.addingTimeInterval(-86_400), kind: .headache)
            ]
            let asked = SingleValueSubject<Void>()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).revision.willReturn(0)
            given(migraineLog).entries(in: .any).willProduce { _ in
                DeferredTask {
                    try? asked.send()
                    return entries
                }.eraseToAnyUnitOfWork()
            }
            let weather = (-240 ... 0).map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_012 + 8 * cos(Double(hour) / 14), unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: 8 + 5 * cos(Double(hour) / 14), unit: .celsius), relativeHumidity: 62
                    )
                ))
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).entries(in: .any).willProduce { interval in
                DeferredTask {
                    weather.filter { entry in
                        if case .reading(let reading) = entry { interval.contains(reading.timestamp) } else { false }
                    }
                }.eraseToAnyUnitOfWork()
            }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
            }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            let summaryWriter = MockSummaryWriter()
            given(summaryWriter).write(.any).willProduce { draft in draft.template }
            // Three conditions, as many as a hunch holds, each with a unit of its own after its threshold.
            let hunch = try Hunch(kinds: .all, conditions: [
                HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002),
                HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11),
                HunchCondition(series: .relativeHumidity, measure: .twentyFourHourChange, direction: .atOrAbove, threshold: 20)
            ])
            let hunchStore = MockHunchStore()
            given(hunchStore).revision.willReturn(1)
            given(hunchStore).hunches().willProduce { DeferredTask { [hunch] }.eraseToAnyUnitOfWork() }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            let calendarUse = MockCalendarUsePreference()
            given(calendarUse).isOn.willReturn(true)
            let healthUse = MockHealthUsePreference()
            given(healthUse).isOn.willReturn(true)
            let medicationUse = MockMedicationUsePreference()
            given(medicationUse).isOn.willReturn(true)
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(false)
            Container.migraineLogClock.register { clock }
            Container.migraineLogStore.register { migraineLog }
            Container.pressureHistoryStore.register { historyStore }
            Container.calendarService.register { calendarService }
            Container.healthService.register { healthService }
            Container.hunchStore.register { hunchStore }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.mainPainKindPreference.register { mainKind }
            Container.pressureUnitPreference.register { unitPreference }
            Container.temperatureUnitPreference.register { temperaturePreference }
            Container.calendarUsePreference.register { calendarUse }
            Container.healthUsePreference.register { healthUse }
            Container.medicationUsePreference.register { medicationUse }
            Container.hunchNotificationPreference.register { hunchPreference }
            Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
            Container.insightsClock.register { AnyClock(TestClock()) }
            Container.summaryWriter.register { summaryWriter }
            Container.announcementService.useProduction()
            Container.insightsModel.useProduction()

            let sut = InsightsView()
            // The polls below run off the main actor, so they hold the inspection rather than the view.
            let inspection = sut.inspection
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(textSize)
            window.traitOverrides.userInterfaceStyle = .light
            window.traitOverrides.horizontalSizeClass = .compact
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 1_200)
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
            // Once the screen is up and reads the log, as an inspection asked for before never comes back.
            try await asked.execute()
            // The hunches opened from their heading, then the builder from the one kept.
            for step in [(tapped: "hunches", shown: "editHunch"), (tapped: "editHunch", shown: "raise3")] {
                try await wait(
                    until: (try? await inspection.inspect { _ = try $0.find(viewWithAccessibilityIdentifier: step.tapped) }) != nil,
                    timeout: .seconds(60)
                )
                // Once, as a second tap would close what the first opened.
                try await inspection.inspect { view in
                    try view.find(viewWithAccessibilityIdentifier: step.tapped).find(ViewType.Button.self).tap()
                }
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
