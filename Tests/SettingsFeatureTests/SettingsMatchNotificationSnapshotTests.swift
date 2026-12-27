import BazelSnapshotTesting
import DependencyInjection
import MigraineLog
import Mockable
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import MigraineRiskService
@testable import SettingsFeature

// The forecast notification's section alone, as its page shows it, under the page's title on the surface, off, on and
// on with notifications refused, each in light and dark at the smallest and largest text sizes. The window is tall enough at both text
// sizes to hold the section.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsMatchNotificationSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func matchNotificationSectionOff(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let preference = MockMatchNotificationPreference()
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_400 : 480

        let sut = SettingsPageLayout(title: SettingsPage.notifications.title) {

            MatchNotificationSection(step: .constant(.off), preference: preference, mainKind: .migraine, deviceName: "iPhone")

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
    func matchNotificationSectionOn(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let preference = MockMatchNotificationPreference()
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_400 : 480

        let sut = SettingsPageLayout(title: SettingsPage.notifications.title) {

            MatchNotificationSection(step: .constant(.on), preference: preference, mainKind: .migraine, deviceName: "iPhone")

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
    func matchNotificationSectionRefusedNamesTheMainKind(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let preference = MockMatchNotificationPreference()
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_400 : 480

        let sut = SettingsPageLayout(title: SettingsPage.notifications.title) {

            MatchNotificationSection(step: .constant(.refused), preference: preference, mainKind: .jointPain(nil), deviceName: "iPhone")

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
