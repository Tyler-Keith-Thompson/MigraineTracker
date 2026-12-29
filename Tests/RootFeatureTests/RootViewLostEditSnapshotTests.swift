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

// The card of three changes to one entry that each failed once History was gone: a new time, another kind and
// what came before it. See RootViewLostMigraineSnapshotTests.swift for how the image is taken.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct RootViewLostEditSnapshotTests {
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

    @Test(arguments: Appearance.allCases)
    func threeChangesNotMade(appearance: Appearance) async throws {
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
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            lost.abandon(.start(Date(timeIntervalSince1970: 1_797_336_000)), to: entry, isMade: false)
            lost.abandon(.kind(.jointPain(.knees)), to: entry, isMade: false)
            lost.abandon(.triggers(Triggers([.stress])), to: entry, isMade: false)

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
                _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraine")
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
                named: appearance.rawValue
            )
        }
    }
}
