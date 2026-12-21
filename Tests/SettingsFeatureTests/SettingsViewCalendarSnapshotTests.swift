import Afluent
import BazelSnapshotTesting
import CalendarService
import CloudSync
import DependencyInjection
import HealthService
import MigraineLog
import MigraineRiskService
import Mockable
import PressureUnits
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import UsageAnalytics
@testable import SettingsFeature

// The calendar section once the person answered: the words for an allowed calendar, a refused
// one and one a restriction on the iPhone turned off, in place of the button. Set up as SettingsViewSnapshotTests.swift, the window tall
// enough at both text sizes to hold every row.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewCalendarSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func settingsViewWithTheCalendarAllowed(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let matchNotification = MockMatchNotificationPreference()
            given(matchNotification).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchNotification }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            Container.calendarService.register { calendarService }
            let deviceSync = MockDeviceSync()
            given(deviceSync)
                .status.willReturn(.syncing)
                .statusUpdates().willProduce { AsyncStream { _ in } }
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
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 11_000 : 1_700

            let sut = SettingsView()
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }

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
    func settingsViewWithTheCalendarRefused(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let matchNotification = MockMatchNotificationPreference()
            given(matchNotification).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchNotification }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.refused)
            Container.calendarService.register { calendarService }
            let deviceSync = MockDeviceSync()
            given(deviceSync)
                .status.willReturn(.syncing)
                .statusUpdates().willProduce { AsyncStream { _ in } }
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
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 11_000 : 1_700

            let sut = SettingsView()
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }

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
    func settingsViewWithTheCalendarRestricted(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let matchNotification = MockMatchNotificationPreference()
            given(matchNotification).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchNotification }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.restricted)
            Container.calendarService.register { calendarService }
            let deviceSync = MockDeviceSync()
            given(deviceSync)
                .status.willReturn(.syncing)
                .statusUpdates().willProduce { AsyncStream { _ in } }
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
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 11_000 : 1_700

            let sut = SettingsView()
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }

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
