import Afluent
import AirQualityHistory
import Announcements
import BarometerService
import CalendarService
import Clocks
import CloudSync
import DependencyInjection
import DesignSystem
import Foundation
import HealthService
import Hunches
import InsightsFeature
import KeySharing
import LocalNotificationsModule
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
import TrainingSetModule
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
// The data is sample data alone, never a person's: an AppStoreSampleHistory of 16 weeks with 14
// migraines, kept in the production in-memory history and log, and its forecast as the forecast
// services' answer. The risk is given rather than fitted (high, with some evidence), so the image
// doesn't wait on a model, but its match is worked out from the history and the forecast as the risk
// service works it out; every other screen works out what it shows from the stores.
//
// Each screen is drawn in a window of the device's size, its safe area the device's rather than the
// simulator's: the hosting controller passes over the window's, and the view is given the device's.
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

        /// What the screens' words call the device.
        var deviceName: String { rawValue }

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
            let sample = AppStoreSampleHistory(endingAt: Self.now, seed: 1)
            try await history.append(sample.weather + sample.barometer).execute()
            for start in sample.migraineStarts {
                try await log.append(MigraineEntry(start: start)).execute()
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            calendar.locale = Locale(identifier: "en_US")
            // As the risk service works it out: the weather's examples from the logging's start,
            // and the hour of now with the forecast's hours after it.
            let firstReading = try #require(sample.weather.first)
            let entries = try await history.entries(in: DateInterval(start: firstReading.timestamp, end: Self.now)).execute()
            let loggingStart = try #require(sample.migraineStarts.first)
            let examples = try TrainingSet(
                entries: entries,
                migraineStarts: [],
                hours: AppStoreSampleHistory.wholeHour(of: loggingStart) ..< Self.now,
                calendar: calendar
            ).examples
            let nowExample = try #require(try TrainingSet(
                entries: entries,
                migraineStarts: [],
                hours: Self.now.addingTimeInterval(-3 * 3_600) ..< Self.now.addingTimeInterval(1),
                calendar: calendar,
                forecast: sample.forecast
            ).examples.last)
            let match = MigraineMatch(
                examples: examples,
                episodeStarts: sample.migraineStarts,
                now: nowExample,
                loggingStart: loggingStart,
                calendar: calendar
            )
            try #require(!match.matches.isEmpty)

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
            // The barometer's newest reading, which sets Home reading the history before it.
            let barometerNow = try #require(sample.barometer.last)
            given(barometerService).readings().willProduce { PressureReadings { continuation in continuation.yield(barometerNow) } }
            Container.barometerService.register { barometerService }
            let onboardingRecord = MockOnboardingRecord()
            given(onboardingRecord).seenPages.willReturn(Set(OnboardingPage.allCases))
            Container.onboardingRecord.register { onboardingRecord }
            Container.optionalFeatureDefaults.useProduction()
            Container.optionalFeaturePreference.useProduction()
            // No place, so Home's barometer reading is kept without one; the forecast is read at the
            // newest weather reading's.
            let locationService = MockLocationService()
            given(locationService).currentLocation().willProduce {
                DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, from in
                DeferredTask {
                    WeatherForecast(readings: sample.forecast.filter { $0.timestamp >= AppStoreSampleHistory.wholeHour(of: from) })
                }.eraseToAnyUnitOfWork()
            }
            Container.weatherForecastService.register { forecastService }
            let airForecastService = MockAirQualityForecastService()
            given(airForecastService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, from in
                DeferredTask {
                    sample.forecast
                        .filter { $0.timestamp >= AppStoreSampleHistory.wholeHour(of: from) }
                        .compactMap { reading in reading.airQuality.map { AirQualityReading(timestamp: reading.timestamp, airQuality: $0) } }
                }.eraseToAnyUnitOfWork()
            }
            Container.airQualityForecastService.register { airForecastService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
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
                        probability: 0.34,
                        median: 0.32,
                        interval: 0.22 ... 0.5,
                        usualProbability: 0.06,
                        migrainesLogged: sample.migraineStarts.count,
                        match: match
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
            Container.insightsCalendar.register { calendar }
            Container.announcementService.useProduction()
            let config = device.config
            let safeArea = config.safeArea

            let sut = RootView()
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.deviceName, device.deviceName)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, timeZone)
                    .safeAreaPadding(EdgeInsets(top: safeArea.top, leading: safeArea.left, bottom: safeArea.bottom, trailing: safeArea.right))
                    .transaction { $0.disablesAnimations = true }
            )
            controller.safeAreaRegions = []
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
                while true {
                    do {
                        try await inspection.inspect { view in try shows(view) }
                        break
                    } catch where ContinuousClock.now < deadline {
                        try await Task.sleep(for: .milliseconds(100))
                    }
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
            if device == .iPhone {
                // A regular width shows the details open, with no disclosure.
                try await inspection.inspect { view in try view.find(button: "Details").tap() }
            }
            try await settle(seconds: 3)
            try write("1-Home")
            try await inspection.inspect { view in try view.find(button: "History").tap() }
            try await settle(seconds: 3)
            // A month, which holds a few migraines' marks, picked through the window as a person
            // would: ViewInspector can't reach into History's own state from RootView.
            let periods = try #require(window.descendant(ofType: UISegmentedControl.self))
            periods.selectedSegmentIndex = 2
            periods.sendActions(for: .valueChanged)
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
            given(onboardingRecord).seenPages.willReturn([])
            given(onboardingRecord).markSeen(.any).willReturn()
            Container.onboardingRecord.register { onboardingRecord }
            Container.optionalFeatureDefaults.useProduction()
            Container.optionalFeaturePreference.useProduction()
            // The onboarding finds which unseen pages were decided elsewhere before it shows: none
            // here, so it starts at its first page.
            let riskService = MockMigraineRiskService()
            given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
            Container.migraineRiskService.register { riskService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.notDetermined)
            Container.calendarService.register { calendarService }
            let deviceSync = MockDeviceSync()
            given(deviceSync).status.willReturn(nil)
            given(deviceSync).isUntouched.willReturn(true)
            Container.deviceSync.register { deviceSync }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            given(mainKind).isPicked.willReturn(false)
            Container.mainPainKindPreference.register { mainKind }
            Container.announcementService.useProduction()
            // What the card of the entries lost saves them again with: there are none here.
            Container.lostMigraines.useProduction()
            Container.migraineLogStore.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(Self.now)
            Container.migraineLogClock.register { clock }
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
                    .environment(\.deviceName, device.deviceName)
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

extension UIView {
    /// The first view under this one, depth first, of `type`.
    @MainActor fileprivate func descendant<View: UIView>(ofType type: View.Type) -> View? {
        for subview in subviews {
            if let match = subview as? View ?? subview.descendant(ofType: type) {
                return match
            }
        }
        return nil
    }
}
