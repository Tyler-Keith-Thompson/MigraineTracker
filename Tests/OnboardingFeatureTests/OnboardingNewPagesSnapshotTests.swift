import Announcements
import Afluent
import BarometerService
import BazelSnapshotTesting
import CalendarService
import CloudSync
import DependencyInjection
import HealthService
import LocalNotificationsModule
import LocationService
import MigraineLog
import MigraineRiskService
import Mockable
import Onboarding
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import UsageAnalytics
import ViewInspector
@testable import OnboardingFeature

// The pages added after the first onboarding, each shown as the only page the person hasn't seen,
// in light and dark at the smallest text size and the largest accessibility one, on the iPhone's
// screen, then each whole on a canvas tall enough for all of it at the largest size; and on an iPad
// in a regular width. Each sets the color scheme and the text size, or the image takes the
// simulator's own settings.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingNewPagesSnapshotTests {
    /// A page added after the first onboarding.
    enum Page: String, CaseIterable, CustomTestStringConvertible {
        case notifications
        case health
        case medications
        case calendar
        case sync
        case mainKind

        var testDescription: String { rawValue }

        var page: OnboardingPage {
            switch self {
            case .notifications: .notifications
            case .health: .health
            case .medications: .medications
            case .calendar: .calendar
            case .sync: .sync
            case .mainKind: .mainKind
            }
        }

        /// What only the page shows once its answer has been read.
        var shown: String {
            switch self {
            case .notifications: "Allow notifications"
            case .health: "Use your Health data for predictions"
            case .medications: "Use your medications for predictions"
            case .calendar: "Use your calendar"
            case .sync: "Keep sync on"
            case .mainKind: "Back pain"
            }
        }
    }

    /// The traits and the canvas a page is drawn with.
    enum Appearance: String, CaseIterable, CustomTestStringConvertible {
        case lightXSmall
        case darkXSmall
        case lightAccessibility5
        case darkAccessibility5
        case wholeAccessibility5

        var testDescription: String { rawValue }

        /// The canvas's height: the iPhone's, or tall enough for the whole page at the largest size.
        var height: CGFloat {
            self == .wholeAccessibility5 ? 3_600 : 844
        }

        var userInterfaceStyle: UIUserInterfaceStyle {
            self == .darkXSmall || self == .darkAccessibility5 ? .dark : .light
        }

        var contentSize: UIContentSizeCategory {
            self == .lightXSmall || self == .darkXSmall ? .extraSmall : .accessibilityExtraExtraExtraLarge
        }
    }

    @Test(arguments: Page.allCases, Appearance.allCases)
    func newOnboardingPage(page: Page, appearance: Appearance) async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            Container.barometerService.register { barometerService }
            Container.locationService.register { MockLocationService() }
            let riskService = MockMigraineRiskService()
            given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
            Container.migraineRiskService.register { riskService }
            let healthService = MockHealthService()
            given(healthService)
                .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.notDetermined)
            Container.calendarService.register { calendarService }
            let deviceSync = MockDeviceSync()
            given(deviceSync).status.willReturn(.syncing)
            given(deviceSync).isUntouched.willReturn(true)
            Container.deviceSync.register { deviceSync }
            let kindPreference = MockMainPainKindPreference()
            given(kindPreference).kind.willReturn(.migraine)
            given(kindPreference).isPicked.willReturn(false)
            Container.mainPainKindPreference.register { kindPreference }
            let emptyLog = MockMigraineLogStore()
            given(emptyLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { emptyLog }
            let record = MockOnboardingRecord()
            given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([page.page]))
            Container.onboardingRecord.register { record }
            Container.announcementService.useProduction()
            let canvas = ViewImageConfig(
                safeArea: ViewImageConfig.iPhone13.safeArea,
                size: CGSize(width: 390, height: appearance.height),
                traits: ViewImageConfig.iPhone13.traits
            )

            let sut = OnboardingView(showing: .unseenPages) {}
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = appearance.contentSize
            window.traitOverrides.userInterfaceStyle = appearance.userInterfaceStyle
            window.frame = CGRect(x: 0, y: 0, width: 390, height: appearance.height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            // Lays the view out now, which subscribes its inspection hook: ViewInspector sends its
            // notice once, so one sent before the view first renders is lost and the wait never ends.
            controller.view.layoutIfNeeded()
            while (try? await sut.inspection.inspect { view in _ = try view.find(button: page.shown) }) == nil {
                await Task.yield()
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: canvas,
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = appearance.contentSize
                        traits.userInterfaceStyle = appearance.userInterfaceStyle
                    }
                ),
                named: "\(page.rawValue)-\(appearance.rawValue)",
                redrawsSymbols: true
            )
        }
    }

    /// The color scheme and text size an iPad page is drawn with.
    enum IPadAppearance: String, CaseIterable, CustomTestStringConvertible {
        case lightXSmall
        case darkXSmall
        case lightAccessibility5
        case darkAccessibility5

        var testDescription: String { rawValue }

        var colorScheme: ColorScheme {
            self == .lightXSmall || self == .lightAccessibility5 ? .light : .dark
        }

        var dynamicTypeSize: DynamicTypeSize {
            self == .lightXSmall || self == .darkXSmall ? .xSmall : .accessibility5
        }
    }

    @Test(arguments: Page.allCases, IPadAppearance.allCases)
    func newOnboardingPageOnAnIPad(page: Page, appearance: IPadAppearance) async throws {
        let colorScheme = appearance.colorScheme
        let dynamicTypeSize = appearance.dynamicTypeSize
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            Container.barometerService.register { barometerService }
            Container.locationService.register { MockLocationService() }
            let riskService = MockMigraineRiskService()
            given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
            Container.migraineRiskService.register { riskService }
            let healthService = MockHealthService()
            given(healthService)
                .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.notDetermined)
            Container.calendarService.register { calendarService }
            let deviceSync = MockDeviceSync()
            given(deviceSync).status.willReturn(.syncing)
            given(deviceSync).isUntouched.willReturn(true)
            Container.deviceSync.register { deviceSync }
            let kindPreference = MockMainPainKindPreference()
            given(kindPreference).kind.willReturn(.migraine)
            given(kindPreference).isPicked.willReturn(false)
            Container.mainPainKindPreference.register { kindPreference }
            let emptyLog = MockMigraineLogStore()
            given(emptyLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { emptyLog }
            let record = MockOnboardingRecord()
            given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([page.page]))
            Container.onboardingRecord.register { record }
            Container.announcementService.useProduction()

            let sut = OnboardingView(showing: .unseenPages) {}
            let controller = UIHostingController(rootView: sut.environment(\.deviceName, "iPad").transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.horizontalSizeClass = .regular
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 1_194, height: 834)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            // Lays the view out now, which subscribes its inspection hook: ViewInspector sends its
            // notice once, so one sent before the view first renders is lost and the wait never ends.
            controller.view.layoutIfNeeded()
            while (try? await sut.inspection.inspect { view in _ = try view.find(button: page.shown) }) == nil {
                await Task.yield()
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPadPro11(.landscape),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = .regular
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(page.rawValue)-\(colorScheme)-\(dynamicTypeSize)",
                redrawsSymbols: true
            )
        }
    }
}
