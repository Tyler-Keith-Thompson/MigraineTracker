import Afluent
import AfluentTesting
import Announcements
import BarometerService
import BazelSnapshotTesting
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
import SnapshotTesting
import SummaryWriting
import SwiftUI
import Testing
import TrainingSetModule
import UIKit
import ViewInspector
import WeatherHistory
@testable import InsightsFeature

// The insights screen on an iPad, in a regular width, light and dark, at the smallest text size and
// the largest accessibility one: the patterns' cards two to a row, and one to a row at the largest
// size. Set up as InsightsViewPatternSnapshotTests.swift, whose history and log these share; this
// sets the horizontal size class too, and the window is an iPad's width and as tall as what scrolls.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct InsightsViewIPadSnapshotTests {
    // The migraines alone: two cards, strongest first, and what was noted before them.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func insightsViewOnAnIPadWithPatterns(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
            let starts: [Date] = (0 ..< 16).map { (index: Int) -> Date in
                let daysBack = Double(30 + 20 * index)
                let hourOfDay = Double(8 + index % 12)
                return Date(timeIntervalSince1970: today - daysBack * 86_400 + hourOfDay * 3_600 + 1_200)
            }
            let week: TimeInterval = 7 * 86_400
            func readings(at moment: Date, change: Double) -> [PressureHistoryEntry] {
                let hour = (moment.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                return [
                    PressureReading(
                        pressure: Measurement(value: 1_013, unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: hour - 86_400),
                        source: .weather
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_013 + change, unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: hour),
                        source: .weather
                    )
                ].map(PressureHistoryEntry.reading)
            }
            let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
            let history: [PressureHistoryEntry] = starts.enumerated().flatMap { index, start in
                readings(at: start, change: index < 8 ? -8 : 8) + weeks.flatMap { weeks in
                    readings(at: start.addingTimeInterval(weeks * week), change: weeks == 1 ? -8 : 0)
                }
            }
            let hunger = try TriggerName("Hunger")
            let entries = starts.enumerated().map { index, start in
                MigraineEntry(start: start).replacingTriggers(with: Triggers(
                    Set([index < 6 ? Trigger.poorSleep : nil, index % 5 == 0 ? Trigger.stress : nil].compactMap { $0 }),
                    other: index == 3 || index == 9 ? hunger : nil
                ))
            }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).revision.willReturn(0)
            // Opened once the screen's task reads the log: by then the screen has appeared and listens
            // for the inspection, which a notice sent earlier would miss for good.
            let asked = SingleValueSubject<Void>()
            given(migraineLog).entries(in: .any).willProduce { _ in
                DeferredTask {
                    try? asked.send()
                    return entries
                }.eraseToAnyUnitOfWork()
            }
            Container.migraineLogStore.register { migraineLog }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let summaryWriter = MockSummaryWriter()
            given(summaryWriter).write(.any).willProduce { draft in draft.template }
            Container.summaryWriter.register { summaryWriter }
            Container.announcementService.useProduction()
            Container.insightsModel.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.hunchStore.register {
                let none = MockHunchStore()
                given(none).revision.willReturn(0)
                given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                return none
            }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.hunchNotificationPreference.register {
                let off = MockHunchNotificationPreference()
                given(off).isOn.willReturn(false)
                return off
            }
            Container.insightsClock.register { AnyClock(TestClock()) }
            let words = "Checked 3 things; 2 stood out."
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_200 : 900

            let sut = InsightsView()
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.horizontalSizeClass = .regular
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 1_194, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(
                        safeArea: ViewImageConfig.iPadPro11(.landscape).safeArea,
                        size: CGSize(width: 1_194, height: height),
                        traits: ViewImageConfig.iPadPro11(.landscape).traits
                    ),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = .regular
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }

    // A pattern from Health: ten migraines on the first day of ten 28-day cycles in a row, each
    // cycle's first five days a flow record each, with the weather at each migraine's hour and its
    // controls' but no change over a day, the first before logging's weeks before. One card, in plain
    // words: "on days of your period", 9 of the 9 with data, an early sign; a holiday is the other
    // thing checked.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func insightsViewOnAnIPadWithAHealthPattern(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let day: TimeInterval = 86_400
            let today = (now.timeIntervalSince1970 / day).rounded(.down) * day
            let cycleStarts = (-1 ... 12).map { today - Double(30 + 28 * $0) * day }
            let starts = cycleStarts[1 ... 10].map { Date(timeIntervalSince1970: $0 + 10 * 3_600 + 20 * 60) }
            let weeks: [Double] = [-4, -3, -2, -1, 0, 1, 2, 3, 4]
            let history: [PressureHistoryEntry] = starts.flatMap { start in
                weeks.map { weeks in
                    let hour = (start.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600 + weeks * 7 * day
                    return PressureHistoryEntry.reading(PressureReading(
                        pressure: Measurement(value: 1_013, unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: hour),
                        source: .weather
                    ))
                }
            }
            let flow = cycleStarts.flatMap { cycleStart in
                (0 ..< 5).map { offset in
                    let dayStart = Date(timeIntervalSince1970: cycleStart + Double(offset) * day)
                    return HealthSample(start: dayStart, end: dayStart.addingTimeInterval(day), value: 1)
                }
            }.filter { $0.start < now }
            let entries = starts.map { MigraineEntry(start: $0) }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).revision.willReturn(0)
            // Opened once the screen's task reads the log: by then the screen has appeared and listens
            // for the inspection, which a notice sent earlier would miss for good.
            let asked = SingleValueSubject<Void>()
            given(migraineLog).entries(in: .any).willProduce { _ in
                DeferredTask {
                    try? asked.send()
                    return entries
                }.eraseToAnyUnitOfWork()
            }
            Container.migraineLogStore.register { migraineLog }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in
                DeferredTask { HealthSamples([.menstrualFlow: flow]) }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let summaryWriter = MockSummaryWriter()
            given(summaryWriter).write(.any).willProduce { draft in draft.template }
            Container.summaryWriter.register { summaryWriter }
            Container.announcementService.useProduction()
            Container.insightsModel.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.hunchStore.register {
                let none = MockHunchStore()
                given(none).revision.willReturn(0)
                given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                return none
            }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.hunchNotificationPreference.register {
                let off = MockHunchNotificationPreference()
                given(off).isOn.willReturn(false)
                return off
            }
            Container.insightsClock.register { AnyClock(TestClock()) }
            let words = "Checked 2 things; 1 stood out."
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 1_400 : 700

            let sut = InsightsView()
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.horizontalSizeClass = .regular
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 1_194, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(
                        safeArea: ViewImageConfig.iPadPro11(.landscape).safeArea,
                        size: CGSize(width: 1_194, height: height),
                        traits: ViewImageConfig.iPadPro11(.landscape).traits
                    ),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = .regular
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }
}
