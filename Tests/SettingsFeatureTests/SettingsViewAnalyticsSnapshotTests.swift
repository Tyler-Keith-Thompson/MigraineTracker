import BazelSnapshotTesting
import DependencyInjection
import Mockable
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import UsageAnalytics
@testable import SettingsFeature

// The usage analytics section alone, as its page shows it, under the page's title on the surface, off and on, each
// in light and dark at the smallest and largest text sizes. The window is tall enough at both text
// sizes to hold the section.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewAnalyticsSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func analyticsSectionOff(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let analytics = MockAnalyticsClient()
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 3_800 : 560

        let sut = SettingsPageLayout(title: SettingsPage.analytics.title) {

            AnalyticsSection(granted: .constant(false), analytics: analytics, deviceName: "iPhone")

        }
        let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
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

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func analyticsSectionOn(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let analytics = MockAnalyticsClient()
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 3_800 : 560

        let sut = SettingsPageLayout(title: SettingsPage.analytics.title) {

            AnalyticsSection(granted: .constant(true), analytics: analytics, deviceName: "iPhone")

        }
        let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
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
