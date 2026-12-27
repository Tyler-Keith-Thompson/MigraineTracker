import Afluent
import AfluentTesting
import Announcements
import BazelSnapshotTesting
import CalendarService
import Clocks
import CloudSync
import DependencyInjection
import DesignSystem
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

// The settings screen on a large iPhone held sideways, a regular width at the default text size, in
// light and dark: the list's rows, with each value and chevron at the trailing margin, and the "Data
// and permissions" page, whose sentences keep to the readable width from the leading edge while its
// headings and buttons start there too. Set up as SettingsViewIPadSnapshotTests.swift.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct SettingsViewIPhoneLandscapeSnapshotTests {
    // The list, its rows spanning the width between the margins.
    @Test(arguments: [ColorScheme.light, .dark])
    func settingsListOnALargeIPhoneHeldSideways(colorScheme: ColorScheme) async throws {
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
            given(calendarService).access.willReturn(.notDetermined)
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
            // Followed once the screen is up, which shows it is live and hears the inspections below.
            let listening = SingleValueSubject<Void>()
            let deviceSync = MockDeviceSync()
            given(deviceSync)
                .status.willReturn(.syncing)
                .statusUpdates().willProduce {
                    try? listening.send()
                    return AsyncStream { _ in }
                }
            Container.deviceSync.register { deviceSync }
            let healthService = MockHealthService()
            // Health's check never answers, so its section shows the same, checking, whenever the image
            // is taken; SettingsViewHealthSnapshotTests pins its answers.
            given(healthService).featureAccess().willProduce {
                DeferredTask { () async throws -> HealthFeatureAccess in
                    // Open until the section's task is cancelled, which ends the wait.
                    let (never, keptOpen) = AsyncStream<Never>.makeStream()
                    for await _ in never { }
                    withExtendedLifetime(keptOpen) { }
                    throw CancellationError()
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
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            // As tall as what scrolls, as wide as a 6.7-inch iPhone held sideways, inset as the
            // system insets it there.
            let size = CGSize(width: 932, height: 600)

            let sut = SettingsView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                // In the environment as well as the traits, as a stack on screen takes its colors and
                // text size from the environment rather than the snapshot's traits.
                rootView: sut
                    .environment(\.deviceName, "iPhone")
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, .large)
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: size)
            window.rootViewController = controller
            // On the controller, as the device's own insets reach the screen, rather than only the
            // snapshot's: a NavigationStack's content takes its safe area from its controller, so the
            // snapshot's alone left the rows under the Dynamic Island while the back button kept clear.
            controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 59, bottom: 21, right: 59)
            // The device's regular width on the controller too, which every controller under it takes:
            // on iOS 27 a page the stack pushes takes its traits from the test host's window, a compact
            // iPhone held upright, rather than from the snapshot's, and so read as compact.
            controller.traitOverrides.horizontalSizeClass = .regular
            window.isHidden = false
            defer { window.isHidden = true }
            // Once the list answers an inspection, the stack has laid out with its bar hidden.
            try await listening.execute()
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "settingsUnits") }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(
                        safeArea: .zero,
                        size: size,
                        traits: ViewImageConfig.iPhone13ProMax(.landscape).traits
                    ),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = .regular
                        traits.preferredContentSizeCategory = .large
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)"
            )
        }
    }

    // The "Data and permissions" page, pushed from the list.
    @Test(arguments: [ColorScheme.light, .dark])
    func settingsPageOnALargeIPhoneHeldSideways(colorScheme: ColorScheme) async throws {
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
            given(calendarService).access.willReturn(.notDetermined)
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
            // Followed once the screen is up, which shows it is live and hears the inspections below.
            let listening = SingleValueSubject<Void>()
            let deviceSync = MockDeviceSync()
            given(deviceSync)
                .status.willReturn(.syncing)
                .statusUpdates().willProduce {
                    try? listening.send()
                    return AsyncStream { _ in }
                }
            Container.deviceSync.register { deviceSync }
            let healthService = MockHealthService()
            // Health's check never answers, so its section shows the same, checking, whenever the image
            // is taken; SettingsViewHealthSnapshotTests pins its answers.
            given(healthService).featureAccess().willProduce {
                DeferredTask { () async throws -> HealthFeatureAccess in
                    // Open until the section's task is cancelled, which ends the wait.
                    let (never, keptOpen) = AsyncStream<Never>.makeStream()
                    for await _ in never { }
                    withExtendedLifetime(keptOpen) { }
                    throw CancellationError()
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
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            // As tall as what scrolls, as wide as a 6.7-inch iPhone held sideways, inset as the
            // system insets it there.
            let size = CGSize(width: 932, height: 1_000)

            let sut = SettingsView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                // In the environment as well as the traits, as a stack on screen takes its colors and
                // text size from the environment rather than the snapshot's traits.
                rootView: sut
                    .environment(\.deviceName, "iPhone")
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, .large)
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: size)
            window.rootViewController = controller
            // On the controller, as the device's own insets reach the screen, rather than only the
            // snapshot's: a NavigationStack's content takes its safe area from its controller, so the
            // snapshot's alone left the rows under the Dynamic Island while the back button kept clear.
            controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 59, bottom: 21, right: 59)
            // The device's regular width on the controller too, which every controller under it takes:
            // on iOS 27 a page the stack pushes takes its traits from the test host's window, a compact
            // iPhone held upright, rather than from the snapshot's, and so read as compact.
            controller.traitOverrides.horizontalSizeClass = .regular
            window.isHidden = false
            defer { window.isHidden = true }
            // Once the list answers an inspection, the stack has laid out with its bar hidden.
            try await listening.execute()
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "settingsUnits") }) != nil,
                timeout: .seconds(60)
            )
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

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(
                        safeArea: .zero,
                        size: size,
                        traits: ViewImageConfig.iPhone13ProMax(.landscape).traits
                    ),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = .regular
                        traits.preferredContentSizeCategory = .large
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)"
            )
        }
    }
}
