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

// The onboarding's first page and its sources on an iPad, in a regular width, light and dark, at the
// smallest text size and the largest accessibility one: the paragraphs held to the width a line reads
// well at, which at the largest size is the screen's, and the actions spanning the width between the
// margins. Each sets the horizontal size class, the color scheme and the text size, or the image
// takes the simulator's own settings.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingViewIPadSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func onboardingFirstPageOnAnIPad(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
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
            while (try? await sut.inspection.inspect { view in _ = try view.find(text: shown) }) == nil {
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
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func sourcesOnAnIPad(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            let shown = "Open Kelman 2007"

            let sut = OnboardingView(showing: .everyPage) {}
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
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
            try await sut.inspection.inspect { view in
                try view.find(button: "Sources").tap()
            }
            while (try? await sut.inspection.inspect { view in _ = try view.find(text: shown) }) == nil {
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
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }
}
