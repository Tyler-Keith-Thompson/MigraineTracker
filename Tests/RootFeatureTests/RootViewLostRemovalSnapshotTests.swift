import Afluent
import AirQualityHistory
import Announcements
import BarometerService
import BazelSnapshotTesting
import CalendarService
import Clocks
import CloudSync
import DependencyInjection
import HealthService
import HistoryBackfill
import Hunches
import InsightsFeature
import KeySharing
import LocationService
import MigraineLog
import MigraineLogging
import MigrainePrediction
import MigraineRiskService
import Mockable
import Onboarding
import OptionalFeatures
import PressureHistory
import PressureUnits
import SettingsFeature
import SnapshotTesting
import SummaryWriting
import SwiftUI
import Testing
import UIKit
import UsageAnalytics
import ViewInspector
import WeatherHistory
@testable import RootFeature

// The card of the entries whose removal failed once no screen showed it, as RootViewLostMigraineSnapshotTests.swift
// draws a save's: one entry, one tried again, one removed and a save beside a removal, and one on an iPad and on an
// iPhone held sideways.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct RootViewLostRemovalSnapshotTests {
    /// Where the entries in the card stand.
    enum Standing: String, CaseIterable, CustomTestStringConvertible {
        case notRemoved
        case stillNotRemoved
        case removed
        case notSavedAndNotRemoved

        var testDescription: String { rawValue }

        var triesAgain: Bool { self == .stillNotRemoved || self == .removed }

        /// What each entry's save or removal ended in once its screen was gone.
        var lost: [MigraineLogState] {
            let migraine = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let knees = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920), kind: .jointPain(.knees))
            return self == .notSavedAndNotRemoved ? [.failed(migraine), .notRemoved(knees)] : [.notRemoved(migraine)]
        }
    }

    /// The color scheme and text size the screen is drawn with.
    enum Appearance: String, CaseIterable, CustomTestStringConvertible {
        case lightXSmall
        case darkXSmall
        case lightAccessibility5
        case darkAccessibility5

        var testDescription: String { rawValue }

        var colorScheme: ColorScheme { self == .lightXSmall || self == .lightAccessibility5 ? .light : .dark }

        var dynamicTypeSize: DynamicTypeSize { self == .lightXSmall || self == .darkXSmall ? .xSmall : .accessibility5 }
    }

    @Test(arguments: Standing.allCases, Appearance.allCases)
    func lostRemoval(standing: Standing, appearance: Appearance) async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let matchNotification = MockMatchNotificationPreference()
            given(matchNotification).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchNotification }
            let quietHours = MockQuietHoursPreference()
            given(quietHours).quietHours.willReturn(.standard)
            Container.quietHoursPreference.register { quietHours }
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
            let onboardingRecord = MockOnboardingRecord()
            given(onboardingRecord).seenPages.willReturn(Set(OnboardingPage.allCases))
            Container.onboardingRecord.register { onboardingRecord }
            Container.optionalFeatureDefaults.useProduction()
            Container.optionalFeaturePreference.useProduction()
            let locationService = MockLocationService()
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register {
                let history = MockPressureHistoryStore()
                given(history).revision.willReturn(0)
                given(history).revision.willReturn(0)
                return history
            }
            Container.locationService.register { locationService }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.airQualityForecastService.register { MockAirQualityForecastService() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog)
                .revision.willReturn(0)
                .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                .remove(.any).willProduce { _ in
                    DeferredTask { if standing != .removed { throw MigraineLogError.cannotSave } }.eraseToAnyUnitOfWork()
                }
            Container.migraineLogStore.register { migraineLog }
            // Not asked yet, so loading the screen writes nothing to Health.
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            given(healthService).delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
            Container.migraineLogClock.register { wallClock }
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.homeClock.register { AnyClock(TestClock()) }
            Container.homeModel.useProduction()
            let defaults = try #require(UserDefaults(suiteName: "RootViewSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            // The risk is worked out apart from what this test pins, so it never arrives.
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
            Container.migraineRiskService.register { riskService }
            Container.dataKeySharing.register { MockDataKeySharing() }
            Container.hunchStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            given(mainKind).isPicked.willReturn(false)
            Container.mainPainKindPreference.register { mainKind }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            Container.announcementService.useProduction()

            let lost = Container.lostMigraines()
            for state in standing.lost {
                state.abandon(
                    health: healthService,
                    records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                    lost: lost,
                    queue: Container.healthWriteQueue()
                )
            }
            if standing.triesAgain, let first = lost.entries.first {
                let work = lost.retry(
                    first.id,
                    log: migraineLog,
                    health: healthService,
                    records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                    queue: Container.healthWriteQueue()
                )
                _ = await work?.value
            }

            let sut = RootView()
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(appearance.dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(appearance.colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            _ = try await started.execute()
            try await sut.inspection.inspect { view in
                try view.find(button: "Home").tap()
            }
            try await sut.inspection.inspect { view in
                _ = try view.find(viewWithAccessibilityIdentifier: standing == .removed ? "lostMigraineDone" : "lostMigraine")
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPhone13,
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(appearance.dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(appearance.colorScheme)
                    }
                ),
                named: "\(standing.rawValue)-\(appearance.rawValue)"
            )
        }
    }

    @Test(arguments: Appearance.allCases)
    func lostRemovalOnAnIPad(appearance: Appearance) async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let matchNotification = MockMatchNotificationPreference()
            given(matchNotification).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchNotification }
            let quietHours = MockQuietHoursPreference()
            given(quietHours).quietHours.willReturn(.standard)
            Container.quietHoursPreference.register { quietHours }
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            given(barometerService).readings().willProduce {
                PressureReadings { continuation in _ = try? started.send(continuation) }
            }
            let onboardingRecord = MockOnboardingRecord()
            given(onboardingRecord).seenPages.willReturn(Set(OnboardingPage.allCases))
            Container.onboardingRecord.register { onboardingRecord }
            Container.optionalFeatureDefaults.useProduction()
            Container.optionalFeaturePreference.useProduction()
            let locationService = MockLocationService()
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register {
                let history = MockPressureHistoryStore()
                given(history).revision.willReturn(0)
                given(history).revision.willReturn(0)
                return history
            }
            Container.locationService.register { locationService }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.airQualityForecastService.register { MockAirQualityForecastService() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog)
                .revision.willReturn(0)
                .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                .remove(.any).willProduce { _ in
                    DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork()
                }
            Container.migraineLogStore.register { migraineLog }
            // Not asked yet, so loading the screen writes nothing to Health.
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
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
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
            Container.migraineLogClock.register { wallClock }
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.homeClock.register { AnyClock(TestClock()) }
            Container.homeModel.useProduction()
            let defaults = try #require(UserDefaults(suiteName: "RootViewIPadSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            // The risk is worked out apart from what this test pins, so it never arrives.
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
            Container.migraineRiskService.register { riskService }
            Container.dataKeySharing.register { MockDataKeySharing() }
            Container.hunchStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            given(mainKind).isPicked.willReturn(false)
            Container.mainPainKindPreference.register { mainKind }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            Container.announcementService.useProduction()

            let lost = Container.lostMigraines()
            for state in Standing.notRemoved.lost {
                state.abandon(
                    health: healthService,
                    records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                    lost: lost,
                    queue: Container.healthWriteQueue()
                )
            }
            let sut = RootView()
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.horizontalSizeClass = .regular
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(appearance.dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(appearance.colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 1_194, height: 834)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            _ = try await started.execute()
            try await sut.inspection.inspect { view in
                try view.find(button: "Home").tap()
            }
            try await sut.inspection.inspect { view in
                _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraine")
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPadPro11(.landscape),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = .regular
                        traits.preferredContentSizeCategory = UIContentSizeCategory(appearance.dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(appearance.colorScheme)
                    }
                ),
                named: appearance.rawValue
            )
        }
    }

    @Test(arguments: Appearance.allCases)
    func lostRemovalOnAnIPhoneHeldSideways(appearance: Appearance) async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let matchNotification = MockMatchNotificationPreference()
            given(matchNotification).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchNotification }
            let quietHours = MockQuietHoursPreference()
            given(quietHours).quietHours.willReturn(.standard)
            Container.quietHoursPreference.register { quietHours }
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
            let onboardingRecord = MockOnboardingRecord()
            given(onboardingRecord).seenPages.willReturn(Set(OnboardingPage.allCases))
            Container.onboardingRecord.register { onboardingRecord }
            Container.optionalFeatureDefaults.useProduction()
            Container.optionalFeaturePreference.useProduction()
            let locationService = MockLocationService()
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register {
                let history = MockPressureHistoryStore()
                given(history).revision.willReturn(0)
                given(history).revision.willReturn(0)
                return history
            }
            Container.locationService.register { locationService }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.airQualityForecastService.register { MockAirQualityForecastService() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog)
                .revision.willReturn(0)
                .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                .remove(.any).willProduce { _ in
                    DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork()
                }
            Container.migraineLogStore.register { migraineLog }
            // Not asked yet, so loading the screen writes nothing to Health.
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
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
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
            Container.migraineLogClock.register { wallClock }
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.homeClock.register { AnyClock(TestClock()) }
            Container.homeModel.useProduction()
            let defaults = try #require(UserDefaults(suiteName: "RootViewSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            // The risk is worked out apart from what this test pins, so it never arrives.
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
            Container.migraineRiskService.register { riskService }
            Container.dataKeySharing.register { MockDataKeySharing() }
            Container.hunchStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            given(mainKind).isPicked.willReturn(false)
            Container.mainPainKindPreference.register { mainKind }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            Container.announcementService.useProduction()

            let lost = Container.lostMigraines()
            for state in Standing.notRemoved.lost {
                state.abandon(
                    health: healthService,
                    records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                    lost: lost,
                    queue: Container.healthWriteQueue()
                )
            }
            let sut = RootView()
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(appearance.dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(appearance.colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            _ = try await started.execute()
            try await sut.inspection.inspect { view in
                try view.find(button: "Home").tap()
            }
            try await sut.inspection.inspect { view in
                _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraine")
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPhone13(.landscape),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(appearance.dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(appearance.colorScheme)
                    }
                ),
                named: appearance.rawValue
            )
        }
    }
}
