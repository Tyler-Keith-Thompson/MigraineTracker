import Afluent
import AfluentTesting
import Announcements
import BazelSnapshotTesting
import CalendarService
import Clocks
import CloudSync
import DependencyInjection
import HealthService
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Mockable
import OptionalFeatures
import PressureUnits
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import UsageAnalytics
import ViewInspector
@testable import SettingsFeature

// The Health section as the person first sees it (the button), once they answered HealthKit's sheet
// (the words in its place), and after HealthKit couldn't ask (the words over the button). Set up as
// SettingsViewSnapshotTests.swift, the window tall enough at both text sizes to hold every row. The
// section finds out whether the person was asked in its task, so each test waits for it to ask, then
// inspects until the step shows, for up to a minute.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct SettingsViewHealthSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func settingsViewOfferingHealth(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            Container.announcementService.useProduction()
            let matchNotification = MockMatchNotificationPreference()
            given(matchNotification).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchNotification }
            let quietHours = MockQuietHoursPreference()
            given(quietHours).quietHours.willReturn(.standard)
            Container.quietHoursPreference.register { quietHours }
            Container.optionalFeatureDefaults.useProduction()
            Container.optionalFeaturePreference.useProduction()
            let riskService = MockMigraineRiskService()
            given(riskService).dayAheadPrecision().willProduce {
                DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
            }
            Container.migraineRiskService.register { riskService }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            Container.calendarService.register { calendarService }
            let calendarUse = MockCalendarUsePreference()
            given(calendarUse)
                .isOn.willReturn(true)
                .updates().willProduce { AsyncStream { _ in } }
            Container.calendarUsePreference.register { calendarUse }
            let healthUse = MockHealthUsePreference()
            given(healthUse)
                .isOn.willReturn(true)
                .updates().willProduce { AsyncStream { _ in } }
            Container.healthUsePreference.register { healthUse }
            let medicationUse = MockMedicationUsePreference()
            given(medicationUse)
                .isOn.willReturn(true)
                .updates().willProduce { AsyncStream { _ in } }
            Container.medicationUsePreference.register { medicationUse }
            let urlOpener = MockURLOpener()
            given(urlOpener).canOpen(.any).willReturn(true)
            Container.settingsClock.register { AnyClock(TestClock()) }
            Container.settingsURLOpener.register { urlOpener }
            let deviceSync = MockDeviceSync()
            given(deviceSync)
                .status.willReturn(.syncing)
                .statusUpdates().willProduce { AsyncStream { _ in } }
            Container.deviceSync.register { deviceSync }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let healthService = MockHealthService()
            let checked = SingleValueSubject<Void>()
            given(healthService).featureAccess().willProduce {
                DeferredTask {
                    try? checked.send()
                    return HealthFeatureAccess.notRequested
                }.eraseToAnyUnitOfWork()
            }
            // The medications' check never answers either; SettingsViewMedicationSnapshotTests pins its answers.
            given(healthService).medicationAccess().willProduce {
                DeferredTask { () async throws -> MedicationAccess in
                    let (never, keptOpen) = AsyncStream<Never>.makeStream()
                    for await _ in never { }
                    withExtendedLifetime(keptOpen) { }
                    throw CancellationError()
                }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 5_000 : 1_000

            let sut = SettingsView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                // In the environment as well as the traits, as the page the stack pushes takes its
                // colors from the environment rather than the window's traits.
                rootView: sut
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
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
            // Once the section's task has asked, the view is live and hears the inspections below.
            try await checked.execute()
            UIView.setAnimationsEnabled(false)
            defer { UIView.setAnimationsEnabled(true) }
            // Its page, pushed from the list, with UIKit's animations off so the push lands at once.
            try await sut.inspection.inspect { view in
                try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(text: "Your calendar") }) != nil,
                timeout: .seconds(60)
            )
            try await wait(
                until: (try? await inspection.inspect { view in
                    guard try view.find(button: "Use your Health data for predictions").isDisabled() == false else { throw CancellationError() }
                }) != nil,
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
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func settingsViewWithHealthInUse(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            Container.announcementService.useProduction()
            let matchNotification = MockMatchNotificationPreference()
            given(matchNotification).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchNotification }
            let quietHours = MockQuietHoursPreference()
            given(quietHours).quietHours.willReturn(.standard)
            Container.quietHoursPreference.register { quietHours }
            Container.optionalFeatureDefaults.useProduction()
            Container.optionalFeaturePreference.useProduction()
            let riskService = MockMigraineRiskService()
            given(riskService).dayAheadPrecision().willProduce {
                DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
            }
            Container.migraineRiskService.register { riskService }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            Container.calendarService.register { calendarService }
            let calendarUse = MockCalendarUsePreference()
            given(calendarUse)
                .isOn.willReturn(true)
                .updates().willProduce { AsyncStream { _ in } }
            Container.calendarUsePreference.register { calendarUse }
            let healthUse = MockHealthUsePreference()
            given(healthUse)
                .isOn.willReturn(true)
                .updates().willProduce { AsyncStream { _ in } }
            Container.healthUsePreference.register { healthUse }
            let medicationUse = MockMedicationUsePreference()
            given(medicationUse)
                .isOn.willReturn(true)
                .updates().willProduce { AsyncStream { _ in } }
            Container.medicationUsePreference.register { medicationUse }
            let urlOpener = MockURLOpener()
            given(urlOpener).canOpen(.any).willReturn(true)
            Container.settingsClock.register { AnyClock(TestClock()) }
            Container.settingsURLOpener.register { urlOpener }
            let deviceSync = MockDeviceSync()
            given(deviceSync)
                .status.willReturn(.syncing)
                .statusUpdates().willProduce { AsyncStream { _ in } }
            Container.deviceSync.register { deviceSync }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let healthService = MockHealthService()
            let checked = SingleValueSubject<Void>()
            given(healthService).featureAccess().willProduce {
                DeferredTask {
                    try? checked.send()
                    return HealthFeatureAccess.requested
                }.eraseToAnyUnitOfWork()
            }
            // The medications' check never answers either; SettingsViewMedicationSnapshotTests pins its answers.
            given(healthService).medicationAccess().willProduce {
                DeferredTask { () async throws -> MedicationAccess in
                    let (never, keptOpen) = AsyncStream<Never>.makeStream()
                    for await _ in never { }
                    withExtendedLifetime(keptOpen) { }
                    throw CancellationError()
                }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 5_000 : 1_000

            let sut = SettingsView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                // In the environment as well as the traits, as the page the stack pushes takes its
                // colors from the environment rather than the window's traits.
                rootView: sut
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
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
            // Once the section's task has asked, the view is live and hears the inspections below.
            try await checked.execute()
            UIView.setAnimationsEnabled(false)
            defer { UIView.setAnimationsEnabled(true) }
            // Its page, pushed from the list, with UIKit's animations off so the push lands at once.
            try await sut.inspection.inspect { view in
                try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(text: "Your calendar") }) != nil,
                timeout: .seconds(60)
            )
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(
                        text: "Headfront uses the Health data you share. Health decides which kinds you share; change them in the Health app."
                    )
                }) != nil,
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
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func settingsViewAfterHealthCouldNotAsk(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            Container.announcementService.useProduction()
            let matchNotification = MockMatchNotificationPreference()
            given(matchNotification).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchNotification }
            let quietHours = MockQuietHoursPreference()
            given(quietHours).quietHours.willReturn(.standard)
            Container.quietHoursPreference.register { quietHours }
            Container.optionalFeatureDefaults.useProduction()
            Container.optionalFeaturePreference.useProduction()
            let riskService = MockMigraineRiskService()
            given(riskService).dayAheadPrecision().willProduce {
                DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
            }
            Container.migraineRiskService.register { riskService }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            Container.calendarService.register { calendarService }
            let calendarUse = MockCalendarUsePreference()
            given(calendarUse)
                .isOn.willReturn(true)
                .updates().willProduce { AsyncStream { _ in } }
            Container.calendarUsePreference.register { calendarUse }
            let healthUse = MockHealthUsePreference()
            given(healthUse)
                .isOn.willReturn(true)
                .updates().willProduce { AsyncStream { _ in } }
            Container.healthUsePreference.register { healthUse }
            let medicationUse = MockMedicationUsePreference()
            given(medicationUse)
                .isOn.willReturn(true)
                .updates().willProduce { AsyncStream { _ in } }
            Container.medicationUsePreference.register { medicationUse }
            let urlOpener = MockURLOpener()
            given(urlOpener).canOpen(.any).willReturn(true)
            Container.settingsClock.register { AnyClock(TestClock()) }
            Container.settingsURLOpener.register { urlOpener }
            let deviceSync = MockDeviceSync()
            given(deviceSync)
                .status.willReturn(.syncing)
                .statusUpdates().willProduce { AsyncStream { _ in } }
            Container.deviceSync.register { deviceSync }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let healthService = MockHealthService()
            let checked = SingleValueSubject<Void>()
            given(healthService)
                .featureAccess().willProduce {
                    DeferredTask {
                        try? checked.send()
                        return HealthFeatureAccess.notRequested
                    }.eraseToAnyUnitOfWork()
                }
                .requestFeatureAuthorization().willProduce {
                    DeferredTask { () throws in throw HealthServiceError.cannotAuthorize }.eraseToAnyUnitOfWork()
                }
                // The medications' check never answers; SettingsViewMedicationSnapshotTests pins its answers.
                .medicationAccess().willProduce {
                    DeferredTask { () async throws -> MedicationAccess in
                        let (never, keptOpen) = AsyncStream<Never>.makeStream()
                        for await _ in never { }
                        withExtendedLifetime(keptOpen) { }
                        throw CancellationError()
                    }.eraseToAnyUnitOfWork()
                }
            Container.healthService.register { healthService }
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 5_000 : 1_000

            let sut = SettingsView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                // In the environment as well as the traits, as the page the stack pushes takes its
                // colors from the environment rather than the window's traits.
                rootView: sut
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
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
            // Once the section's task has asked, the view is live and hears the inspections below.
            try await checked.execute()
            UIView.setAnimationsEnabled(false)
            defer { UIView.setAnimationsEnabled(true) }
            // Its page, pushed from the list, with UIKit's animations off so the push lands at once.
            try await sut.inspection.inspect { view in
                try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(text: "Your calendar") }) != nil,
                timeout: .seconds(60)
            )
            try await wait(
                until: (try? await inspection.inspect { view in
                    guard try view.find(button: "Use your Health data for predictions").isDisabled() == false else { throw CancellationError() }
                }) != nil,
                timeout: .seconds(60)
            )
            try await inspection.inspect { view in
                try view.find(button: "Use your Health data for predictions").tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(text: "Health couldn't ask just now. Try again.")
                    guard try view.find(button: "Use your Health data for predictions").isDisabled() == false else { throw CancellationError() }
                }) != nil,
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
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }
}
