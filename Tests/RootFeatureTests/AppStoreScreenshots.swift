import Afluent
import AirQualityHistory
import BarometerService
import CalendarService
import Clocks
import CloudSync
import DependencyInjection
import Foundation
import HealthService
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
import PressureHistory
import PressureUnits
import SampleData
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

// The App Store's screenshots (`just app-store-screenshots`), drawn the way the snapshot tests draw
// a screen, at the pixel sizes App Store Connect asks for: the 6.9-inch iPhone's 1320 × 2868 (440 ×
// 956 points at 3×) and the 13-inch iPad's 2064 × 2752 (1032 × 1376 points at 2×), both upright, in
// light mode at the default text size, in US English on a clock in Chicago. Each PNG goes to the
// directory APP_STORE_SCREENSHOTS_DIR names, which the recipe passes with --test_env; without it the
// suite is skipped, so `just test` draws nothing. Nothing is compared: fastlane deliver uploads what
// this writes from fastlane/screenshots/en-US.
//
// The data is sample data alone, never a person's: four SampleWeeks back to back, each ending on a
// front's drop with a migraine as it starts, kept in the production in-memory history and log. The
// risk is given rather than fitted (high, too few migraines to say more than an early sign), so the
// image doesn't wait on a model; every other screen works out what it shows from the stores.
@MainActor
@Suite(
    .serialized,
    .timeLimit(.minutes(5)),
    .enabled(if: ProcessInfo.processInfo.environment["APP_STORE_SCREENSHOTS_DIR"] != nil)
)
struct AppStoreScreenshots {
    enum Device: String, CaseIterable, CustomTestStringConvertible {
        case iPhone
        case iPad

        var testDescription: String { rawValue }

        var config: ViewImageConfig {
            switch self {
            case .iPhone:
                ViewImageConfig(
                    safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
                    size: CGSize(width: 440, height: 956),
                    traits: UITraitCollection { traits in
                        traits.displayScale = 3
                        traits.userInterfaceIdiom = .phone
                        traits.horizontalSizeClass = .compact
                        traits.verticalSizeClass = .regular
                    }
                )
            case .iPad:
                ViewImageConfig(
                    safeArea: UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0),
                    size: CGSize(width: 1_032, height: 1_376),
                    traits: UITraitCollection { traits in
                        traits.displayScale = 2
                        traits.userInterfaceIdiom = .pad
                        traits.horizontalSizeClass = .regular
                        traits.verticalSizeClass = .regular
                    }
                )
            }
        }
    }

    // 16:20 in Chicago on Tuesday, Dec 15 2026: within half an hour of the newest weather reading
    // (16:00), so Home's trend, read at the barometer's newest minute, has one.
    static let now = Date(timeIntervalSince1970: 1_797_373_200)
    static let weeks = 4

    @Test(arguments: Device.allCases)
    func screens(device: Device) async throws {
        let directory = try #require(ProcessInfo.processInfo.environment["APP_STORE_SCREENSHOTS_DIR"])
        let timeZone = try #require(TimeZone(identifier: "America/Chicago"))
        let systemTimeZone = NSTimeZone.default
        NSTimeZone.default = timeZone
        defer { NSTimeZone.default = systemTimeZone }
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let history = Container.pressureHistoryStore()
            let log = Container.migraineLogStore()
            let sampleWeeks = (0 ..< Self.weeks).reversed().map { weeksBack in
                SampleWeek(endingAt: Self.now.addingTimeInterval(-Double(weeksBack) * 7 * 86_400), seed: 1)
            }
            for week in sampleWeeks {
                try await history.append(week.readings).execute()
                for start in week.migraineStarts {
                    try await log.append(MigraineEntry(start: start)).execute()
                }
            }
            let migrainesLogged = sampleWeeks.reduce(0) { $0 + $1.migraineStarts.count }

            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let matchNotification = MockMatchNotificationPreference()
            given(matchNotification).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchNotification }
            let quietHours = MockQuietHoursPreference()
            given(quietHours).quietHours.willReturn(.standard)
            Container.quietHoursPreference.register { quietHours }
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            // The barometer's newest reading of the week, which sets Home reading the history before it.
            let barometerNow = try #require(sampleWeeks.last?.barometer.last)
            given(barometerService).readings().willProduce { PressureReadings { continuation in continuation.yield(barometerNow) } }
            Container.barometerService.register { barometerService }
            let onboardingRecord = MockOnboardingRecord()
            given(onboardingRecord).isFinished.willReturn(true)
            Container.onboardingRecord.register { onboardingRecord }
            // No place, so Home's barometer reading is kept without one and no forecast is read.
            let locationService = MockLocationService()
            given(locationService).currentLocation().willProduce {
                DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.airQualityForecastService.register { MockAirQualityForecastService() }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(Self.now)
            Container.migraineLogClock.register { clock }
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.homeClock.register { AnyClock(TestClock()) }
            Container.homeModel.useProduction()
            let defaults = try #require(UserDefaults(suiteName: "AppStoreScreenshots.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                        probability: 0.35,
                        median: 0.35,
                        interval: 0.15 ... 0.6,
                        usualProbability: 0.08,
                        migrainesLogged: migrainesLogged
                    ))]))
                    continuation.finish()
                }
            }
            given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.allowed }.eraseToAnyUnitOfWork() }
            Container.migraineRiskService.register { riskService }
            Container.dataKeySharing.register { MockDataKeySharing() }
            Container.storedWeatherReadings.useProduction()
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let calendarService = MockCalendarService()
            given(calendarService)
                .access.willReturn(.notDetermined)
                .load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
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
            let summaryWriter = MockSummaryWriter()
            given(summaryWriter).write(.any).willProduce { draft in draft.template }
            Container.summaryWriter.register { summaryWriter }
            Container.insightsModel.useProduction()
            Container.hunchStore.register {
                let none = MockHunchStore()
                given(none).revision.willReturn(0)
                given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                return none
            }
            Container.hunchNotificationPreference.register {
                let off = MockHunchNotificationPreference()
                given(off).isOn.willReturn(false)
                return off
            }
            Container.insightsClock.register { AnyClock(TestClock()) }
            Container.insightsCalendar.register {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = timeZone
                calendar.locale = Locale(identifier: "en_US")
                return calendar
            }
            let config = device.config

            let sut = RootView()
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, timeZone)
                    .transaction { $0.disablesAnimations = true }
            )
            // The device's traits on the controller itself: the screens' own state (History's @State)
            // lives in this window, which SnapshotTesting's strategy would move into one of its own.
            controller.traitOverrides.userInterfaceIdiom = config.traits.userInterfaceIdiom
            controller.traitOverrides.horizontalSizeClass = config.traits.horizontalSizeClass
            controller.traitOverrides.verticalSizeClass = config.traits.verticalSizeClass
            controller.traitOverrides.preferredContentSizeCategory = .large
            controller.traitOverrides.userInterfaceStyle = .light
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: config.size ?? .zero)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            controller.view.layoutIfNeeded()

            // ViewInspector reads RootView's state and HomeModel's, not a child screen's @State, so a
            // screen it can't see into (History, Insights) is given a few seconds to read the stores
            // and lay out: this draws images rather than pinning behaviour, so a wait costs nothing
            // but time.
            @MainActor func settle(seconds: Int) async throws {
                try await Task.sleep(for: .seconds(seconds))
            }
            @MainActor func waitUntil(_ shows: @escaping (InspectableView<ViewType.View<RootView>>) throws -> Void) async throws {
                let deadline = ContinuousClock.now + .seconds(20)
                while (try? await inspection.inspect { view in try shows(view) }) == nil {
                    try #require(ContinuousClock.now < deadline)
                    try await Task.sleep(for: .milliseconds(100))
                }
                try await settle(seconds: 1)
            }
            @MainActor func write(_ name: String) throws {
                let format = UIGraphicsImageRendererFormat()
                format.scale = config.traits.displayScale
                let png: Data? = UIGraphicsImageRenderer(bounds: window.bounds, format: format).pngData { _ in
                    _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                let data = try #require(png)
                let url = URL(filePath: directory, directoryHint: .isDirectory).appending(path: "\(device.rawValue)-\(name).png")
                try data.write(to: url)
            }

            try await waitUntil { view in try view.find(button: "Home").tap() }
            try await waitUntil { view in _ = try view.find(text: "High migraine risk") }
            try await settle(seconds: 3)
            try write("1-Home")
            try await inspection.inspect { view in try view.find(button: "History").tap() }
            try await settle(seconds: 8)
            try write("2-History")
            try await inspection.inspect { view in try view.find(button: "Insights").tap() }
            try await settle(seconds: 15)
            try write("3-Insights")
        }
    }

    @Test(arguments: Device.allCases)
    func onboarding(device: Device) async throws {
        let directory = try #require(ProcessInfo.processInfo.environment["APP_STORE_SCREENSHOTS_DIR"])
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            given(barometerService).authorizationStatus.willReturn(.notDetermined)
            Container.barometerService.register { barometerService }
            let locationService = MockLocationService()
            given(locationService).authorizationStatus.willReturn(.notDetermined)
            Container.locationService.register { locationService }
            let onboardingRecord = MockOnboardingRecord()
            given(onboardingRecord).isFinished.willReturn(false)
            Container.onboardingRecord.register { onboardingRecord }
            let config = device.config
            let traits = UITraitCollection { traits in
                traits.preferredContentSizeCategory = .large
                traits.userInterfaceStyle = .light
            }
            let shown = "Weather is a common migraine trigger"

            let sut = RootView()
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: config.size ?? .zero)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            controller.view.layoutIfNeeded()
            let deadline = ContinuousClock.now + .seconds(60)
            while (try? await inspection.inspect { view in _ = try view.find(text: shown) }) == nil {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(100))
            }

            let image = await withCheckedContinuation { continuation in
                Snapshotting<UIViewController, UIImage>.image(on: config, traits: traits)
                    .snapshot(controller)
                    .run { continuation.resume(returning: $0) }
            }
            // Drawn again at the device's own scale: the snapshot takes the simulator's (3×), which
            // would make the iPad's image 3096 × 4128.
            let format = UIGraphicsImageRendererFormat()
            format.scale = config.traits.displayScale
            let png: Data? = UIGraphicsImageRenderer(size: image.size, format: format).pngData { _ in
                image.draw(in: CGRect(origin: .zero, size: image.size))
            }
            let data = try #require(png)
            let url = URL(filePath: directory, directoryHint: .isDirectory).appending(path: "\(device.rawValue)-4-Onboarding.png")
            try data.write(to: url)
        }
    }
}
