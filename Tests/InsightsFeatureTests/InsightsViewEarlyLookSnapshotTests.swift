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

// The screen with early looks: while recent migraines wait for the week after them, and once
// patterns lead with one migraine still waiting; light and dark, at the smallest text size and the
// largest. The histories are InsightsViewTests.swift's for the same two states: every hour of the
// weather, the pressure 8 hPa lower from midnight to 06:00 on the migraines' days and every
// sixteenth, falling slowly every sixteenth between, or 8 hPa lower every eighth day. Each
// renders in a window of the test host's scene, tall enough for the whole screen, and waits until
// the insights show.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct InsightsViewEarlyLookSnapshotTests {
    // Five migraines on every other day of the last nine: one usable, four waiting, the latest three
    // looked at together, a card for each of the two falls before all three.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func insightsViewWithEarlyLooks(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
            let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
            let starts = [0.0, 2, 4, 6, 8].map { Date(timeIntervalSince1970: today - $0 * 86_400 + 2 * 3_600 + 1_200) }
            let history: [PressureHistoryEntry] = (0 ... 40 * 24).map { hoursBefore in
                let hour = lastHour - Double(hoursBefore)
                let day = Int(hour / 24)
                let daysAgo = Int(today / 86_400) - day
                let sharp = (daysAgo <= 8 && daysAgo % 2 == 0 || day % 16 == 0) && Int(hour) % 24 < 6
                let slow = day % 16 == 8 && Int(hour) % 24 < 10
                return .reading(
                    PressureReading(
                        pressure: Measurement(
                            value: sharp ? 1_005 : slow ? 1_013 - 0.9 * Double(Int(hour) % 24 + 1) : 1_013,
                            unit: .hectopascals
                        ),
                        timestamp: Date(timeIntervalSince1970: hour * 3_600),
                        source: .weather
                    )
                )
            }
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
            let words = "Your latest migraines"
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 30_000 : 4_000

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
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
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
                    on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: CGSize(width: 390, height: height), traits: .init()),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)",
                redrawsSymbols: true
            )
        }
    }

    // Five migraines a month or more ago give two patterns; a sixth from two days ago still waits.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func insightsViewWithPatternsAndALatestMigraine(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
            let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
            let starts = [42.0, 34, 26, 18, 10, 2].map { Date(timeIntervalSince1970: today - $0 * 86_400 + 2 * 3_600 + 1_200) }
            let history: [PressureHistoryEntry] = (0 ... 1_983).map { hoursBefore in
                let hour = lastHour - Double(hoursBefore)
                let low = Int(hour / 24) % 8 == 0 && Int(hour) % 24 < 6
                return .reading(
                    PressureReading(
                        pressure: Measurement(value: low ? 1_005 : 1_013, unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: hour * 3_600),
                        source: .weather
                    )
                )
            }
            // A headache logged long before, outside the history: the person has logged since then.
            let entries = starts.map { MigraineEntry(start: $0) } + [MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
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
            let words = "Your latest migraine"
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 20_000 : 3_000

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
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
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
                    on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: CGSize(width: 390, height: height), traits: .init()),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)",
                redrawsSymbols: true
            )
        }
    }

    // The same screen as the first a person sees it on the smallest iPhone, an SE's 375 by 667 points,
    // light, at the default text size: the summary and the cards lead.
    @Test func insightsViewOnAnIPhoneSE() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
            let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
            let starts = [42.0, 34, 26, 18, 10, 2].map { Date(timeIntervalSince1970: today - $0 * 86_400 + 2 * 3_600 + 1_200) }
            let history: [PressureHistoryEntry] = (0 ... 1_983).map { hoursBefore in
                let hour = lastHour - Double(hoursBefore)
                let low = Int(hour / 24) % 8 == 0 && Int(hour) % 24 < 6
                return .reading(
                    PressureReading(
                        pressure: Measurement(value: low ? 1_005 : 1_013, unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: hour * 3_600),
                        source: .weather
                    )
                )
            }
            // A headache logged long before, outside the history: the person has logged since then.
            let entries = starts.map { MigraineEntry(start: $0) } + [MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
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
            let words = "Your latest migraine"
            let size = CGSize(width: 375, height: 667)

            let sut = InsightsView()
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.colorScheme, .light)
                    .environment(\.dynamicTypeSize, .large)
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = .large
            window.traitOverrides.userInterfaceStyle = .light
            window.frame = CGRect(origin: .zero, size: size)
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
                    on: ViewImageConfig(safeArea: ViewImageConfig.iPhoneSe.safeArea, size: size, traits: .init()),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = .large
                        traits.userInterfaceStyle = .light
                    }
                ),
                named: "light-large",
                redrawsSymbols: true
            )
        }
    }
}
