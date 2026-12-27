import Afluent
import AfluentTesting
import Announcements
import BazelSnapshotTesting
import CalendarService
import Clocks
import ConcurrencyExtras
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
import Synchronization
import Testing
import TrainingSetModule
import UIKit
import ViewInspector
import WeatherHistory
@testable import InsightsFeature

// The insights kept from the screen before, shown again while an entry logged meanwhile has them
// worked out again for over two seconds: "Updating…" under the note. The log is empty and the main
// kind joint pain; the second read of the log waits for the test, which advances the insights clock
// two seconds, under withMainSerialExecutor (see InsightsViewTests.swift). Light and dark, at the
// smallest text size and the largest, on an iPhone and an iPad.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct InsightsViewUpdatingSnapshotTests {
    // An iPhone's width.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func insightsUpdating(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogClock.register { clock }
                let logRevision = Mutex(0)
                // Each read of the log opens one of these: by then the screen has appeared and listens
                // for the inspection, which a notice sent earlier would miss for good.
                let firstAsked = SingleValueSubject<Void>()
                let refreshAsked = SingleValueSubject<Void>()
                let refreshAnswer = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willProduce { logRevision.withLock { $0 } }
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        if logRevision.withLock({ $0 }) > 0 {
                            try? refreshAsked.send()
                            try await refreshAnswer.execute()
                        } else {
                            try? firstAsked.send()
                        }
                        return [MigraineEntry]()
                    }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.jointPain(nil))
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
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
                Container.summaryWriter.register { MockSummaryWriter() }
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
                let testClock = TestClock()
                Container.insightsClock.register { AnyClock(testClock) }
                let words = "Log 5 episodes of joint pain and Headfront will start looking for patterns."
                let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_400 : 900
                // tools/test_host runs every simulator test inside an app, so a scene is connected.
                let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
                let first = InsightsView()
                let firstInspection = first.inspection
                let firstWindow = UIWindow(windowScene: scene)
                firstWindow.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                firstWindow.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                firstWindow.frame = CGRect(x: 0, y: 0, width: 390, height: 900)
                firstWindow.rootViewController = UIHostingController(rootView: first.environment(\.locale, Locale(identifier: "en_US")))
                firstWindow.isHidden = false
                try await firstAsked.execute()
                try await wait(
                    until: (try? await firstInspection.inspect { view in _ = try view.find(text: words) }) != nil,
                    timeout: .seconds(60)
                )
                firstWindow.isHidden = true
                logRevision.withLock { $0 += 1 }

                let sut = InsightsView()
                let inspection = sut.inspection
                let controller = UIHostingController(
                    rootView: sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .transaction { $0.disablesAnimations = true }
                )
                let window = UIWindow(windowScene: scene)
                window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
                window.rootViewController = controller
                window.isHidden = false
                defer { window.isHidden = true }
                try await refreshAsked.execute()
                try await wait(until: (try? await testClock.checkSuspension()) == nil, timeout: .seconds(60))
                await testClock.advance(by: .seconds(2))
                try await wait(
                    until: (try? await inspection.inspect { view in _ = try view.find(text: "Updating…") }) != nil,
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
                try refreshAnswer.send()
            }
        }
    }

    // An iPad's regular width.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func insightsUpdatingOnAnIPad(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogClock.register { clock }
                let logRevision = Mutex(0)
                // Each read of the log opens one of these: by then the screen has appeared and listens
                // for the inspection, which a notice sent earlier would miss for good.
                let firstAsked = SingleValueSubject<Void>()
                let refreshAsked = SingleValueSubject<Void>()
                let refreshAnswer = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willProduce { logRevision.withLock { $0 } }
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        if logRevision.withLock({ $0 }) > 0 {
                            try? refreshAsked.send()
                            try await refreshAnswer.execute()
                        } else {
                            try? firstAsked.send()
                        }
                        return [MigraineEntry]()
                    }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.jointPain(nil))
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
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
                Container.summaryWriter.register { MockSummaryWriter() }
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
                let testClock = TestClock()
                Container.insightsClock.register { AnyClock(testClock) }
                let words = "Log 5 episodes of joint pain and Headfront will start looking for patterns."
                let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_400 : 900
                // tools/test_host runs every simulator test inside an app, so a scene is connected.
                let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
                let first = InsightsView()
                let firstInspection = first.inspection
                let firstWindow = UIWindow(windowScene: scene)
                firstWindow.traitOverrides.horizontalSizeClass = .regular
                firstWindow.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                firstWindow.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                firstWindow.frame = CGRect(x: 0, y: 0, width: 390, height: 900)
                firstWindow.rootViewController = UIHostingController(rootView: first.environment(\.locale, Locale(identifier: "en_US")))
                firstWindow.isHidden = false
                try await firstAsked.execute()
                try await wait(
                    until: (try? await firstInspection.inspect { view in _ = try view.find(text: words) }) != nil,
                    timeout: .seconds(60)
                )
                firstWindow.isHidden = true
                logRevision.withLock { $0 += 1 }

                let sut = InsightsView()
                let inspection = sut.inspection
                let controller = UIHostingController(
                    rootView: sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .transaction { $0.disablesAnimations = true }
                )
                let window = UIWindow(windowScene: scene)
                window.traitOverrides.horizontalSizeClass = .regular
                window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                window.frame = CGRect(x: 0, y: 0, width: 1_194, height: height)
                window.rootViewController = controller
                window.isHidden = false
                defer { window.isHidden = true }
                try await refreshAsked.execute()
                try await wait(until: (try? await testClock.checkSuspension()) == nil, timeout: .seconds(60))
                await testClock.advance(by: .seconds(2))
                try await wait(
                    until: (try? await inspection.inspect { view in _ = try view.find(text: "Updating…") }) != nil,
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
                    named: "\(colorScheme)-\(dynamicTypeSize)",
                    redrawsSymbols: true
                )
                try refreshAnswer.send()
            }
        }
    }
}
