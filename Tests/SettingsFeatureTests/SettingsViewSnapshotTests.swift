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

// Each unit picked, in light and dark, at the smallest text size and the largest accessibility
// one. Each sets the color scheme and the text size, or the image takes the simulator's own
// settings. The screen starts no work, so it is drawn as soon as it is hosted. At the accessibility
// size the window is as tall as the list, so the image holds every row.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct SettingsViewSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func settingsViewWithInchesOfMercury(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_600 : 844

            let sut = SettingsView()

            // The poll below runs off the main actor, so it holds the inspection rather than the view.

            let inspection = sut.inspection
            let controller = UIHostingController(
                // In the environment as well as the traits, as a stack on screen takes its colors and
                // text size from the environment rather than the snapshot's traits.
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
            // Once the list answers an inspection, the stack has laid out with its bar hidden.
            try await listening.execute()
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "settingsUnits") }) != nil,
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
    func settingsViewWithHectopascalsAndCelsius(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            given(unitPreference).unit.willReturn(.hectopascals)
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
            given(temperaturePreference).unit.willReturn(.celsius)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_600 : 844

            let sut = SettingsView()

            // The poll below runs off the main actor, so it holds the inspection rather than the view.

            let inspection = sut.inspection
            let controller = UIHostingController(
                // In the environment as well as the traits, as a stack on screen takes its colors and
                // text size from the environment rather than the snapshot's traits.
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
            // Once the list answers an inspection, the stack has laid out with its bar hidden.
            try await listening.execute()
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "settingsUnits") }) != nil,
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

    // The narrowest iPhone the app runs on, at the default text size: the list fits without
    // scrolling, each row's name and value on one line.
    @Test func settingsViewOnASmallPhone() async throws {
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
            let size = CGSize(width: 375, height: 667)

            let sut = SettingsView()

            // The poll below runs off the main actor, so it holds the inspection rather than the view.

            let inspection = sut.inspection
            let controller = UIHostingController(
                // In the environment as well as the traits, as a stack on screen takes its colors and
                // text size from the environment rather than the snapshot's traits.
                rootView: sut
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
            // Once the list answers an inspection, the stack has laid out with its bar hidden.
            try await listening.execute()
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "settingsUnits") }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(safeArea: ViewImageConfig.iPhone8.safeArea, size: size, traits: .init()),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = .large
                        traits.userInterfaceStyle = .light
                    }
                ),
                named: "light-large"
            )
        }
    }
}
