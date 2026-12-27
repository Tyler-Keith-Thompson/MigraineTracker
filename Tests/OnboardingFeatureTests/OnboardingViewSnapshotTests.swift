import Announcements
import Afluent
import BarometerService
import BazelSnapshotTesting
import DependencyInjection
import LocationService
import CalendarService
import CloudSync
import HealthService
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

// Every page, and the sources screen, in light and dark at the smallest text size and the largest
// accessibility one, on the iPhone's screen; then each whole on a canvas tall enough for all of it
// at the largest size, since the page scrolls there and the screen shows only its top. Each sets the
// color scheme and the text size, or the image takes the simulator's own settings.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingViewSnapshotTests {
    /// What the test taps through to before it draws.
    enum Page: String, CaseIterable, CustomTestStringConvertible {
        case weather
        case pressure
        case headfront
        case motion
        case motionAllowed
        case location
        case locationRefused
        case analytics
        case sources

        var testDescription: String { rawValue }

        /// How many times the test taps Next from the first page.
        var nexts: Int {
            switch self {
            case .weather, .sources: 0
            case .pressure: 1
            case .headfront: 2
            case .motion, .motionAllowed, .location, .locationRefused, .analytics: 3
            }
        }

        /// What only the page shows once its answer has been read.
        var shown: String {
            switch self {
            case .weather: "Weather is a common migraine trigger"
            case .pressure: "Falling pressure, and it differs for each person"
            case .headfront: "What Headfront does"
            case .motion: "Allow motion access"
            case .motionAllowed: "You've allowed this."
            case .location: "Allow location"
            case .locationRefused: "You've said no. To change that, open the Settings app, then Headfront."
            case .analytics: "Share how I use Headfront"
            case .sources: "Open Kelman 2007"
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
    func onboardingPage(page: Page, appearance: Appearance) async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let barometerService = MockBarometerService()
            given(barometerService).authorizationStatus.willReturn(page == .motionAllowed ? .authorized : .notDetermined)
            given(barometerService).isAvailable.willReturn(true)
            Container.barometerService.register { barometerService }
            let locationService = MockLocationService()
            given(locationService).authorizationStatus.willReturn(page == .locationRefused ? .denied : .notDetermined)
            Container.locationService.register { locationService }
            Container.onboardingRecord.register { MockOnboardingRecord() }
            Container.announcementService.useProduction()
            Container.migraineRiskService.register { MockMigraineRiskService() }
            Container.healthService.register { MockHealthService() }
            Container.calendarService.register { MockCalendarService() }
            Container.deviceSync.register { MockDeviceSync() }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            let canvas = ViewImageConfig(
                safeArea: ViewImageConfig.iPhone13.safeArea,
                size: CGSize(width: 390, height: appearance.height),
                traits: ViewImageConfig.iPhone13.traits
            )

            let sut = OnboardingView(showing: .everyPage) {}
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
            for _ in 0 ..< page.nexts {
                try await sut.inspection.inspect { view in
                    try view.find(button: "Next").tap()
                }
            }
            if page == .location || page == .locationRefused || page == .analytics {
                while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Not now") }) == nil {
                    await Task.yield()
                }
                try await sut.inspection.inspect { view in
                    try view.find(button: "Not now").tap()
                }
            }
            if page == .analytics {
                while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                    await Task.yield()
                }
                try await sut.inspection.inspect { view in
                    try view.find(button: "Not now").tap()
                }
            }
            if page == .sources {
                try await sut.inspection.inspect { view in
                    try view.find(button: "Sources").tap()
                }
            }
            while (try? await sut.inspection.inspect { view in _ = try view.find(text: page.shown) }) == nil {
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
}
