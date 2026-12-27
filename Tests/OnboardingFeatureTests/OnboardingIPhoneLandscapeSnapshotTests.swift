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

// The onboarding's first page on a large iPhone held sideways, a regular width at the default text
// size, light and dark: the paragraphs keep to the width a line reads well at from the title's edge,
// and the pinned actions span the width between the margins, as Home's button does. Set up as
// OnboardingViewIPadSnapshotTests.swift, inset as the system insets the screen held sideways.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingIPhoneLandscapeSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func onboardingFirstPageOnALargeIPhoneHeldSideways(colorScheme: ColorScheme) async throws {
        try await withTestContainer {
            let analytics = MockAnalyticsClient()
            given(analytics).isGranted.willReturn(false)
            Container.analyticsClient.register { analytics }
            let barometerService = MockBarometerService()
            given(barometerService).authorizationStatus.willReturn(.notDetermined)
            Container.barometerService.register { barometerService }
            let locationService = MockLocationService()
            given(locationService).authorizationStatus.willReturn(.notDetermined)
            Container.locationService.register { locationService }
            Container.onboardingRecord.register { MockOnboardingRecord() }
            Container.announcementService.useProduction()
            Container.migraineRiskService.register { MockMigraineRiskService() }
            Container.healthService.register { MockHealthService() }
            Container.calendarService.register { MockCalendarService() }
            Container.deviceSync.register { MockDeviceSync() }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            let shown = "Weather is a common migraine trigger"

            let sut = OnboardingView(showing: .everyPage) {}
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, .large)
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.horizontalSizeClass = .regular
            window.traitOverrides.preferredContentSizeCategory = .large
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 932, height: 430)
            window.rootViewController = controller
            // On the controller rather than the snapshot's window: a snapshot inset at the top or sides
            // draws its view at the window's origin, where iOS 27 also insets it by the test host's
            // portrait status bar (54 points), which an iPhone held sideways hides. With the snapshot's
            // safe area zero the view draws off screen, clear of it, and takes the insets below alone.
            controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 59, bottom: 21, right: 59)
            window.isHidden = false
            defer { window.isHidden = true }
            // Lays the view out now, which subscribes its inspection hook: ViewInspector sends its
            // notice once, so one sent before the view first renders is lost and the wait never ends.
            controller.view.layoutIfNeeded()
            while (try? await sut.inspection.inspect { view in _ = try view.find(text: shown) }) == nil {
                await Task.yield()
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(
                        safeArea: .zero,
                        size: CGSize(width: 932, height: 430),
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
