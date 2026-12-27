import BazelSnapshotTesting
import Mockable
import OptionalFeatures
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import SettingsFeature

// The Try new features page alone, as the settings push it, so no image catches the back button
// mid-transition: a feature on, on an iPhone in light and dark at the smallest text size and the
// largest accessibility one, and on an iPad in a regular width; and off, at the default size. The mock
// is never called, as nothing is tapped.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsNewFeaturesPageSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func newFeaturesPageWithAFeatureOn(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let size = CGSize(width: 390, height: dynamicTypeSize.isAccessibilitySize ? 2_300 : 600)
        let preference = MockOptionalFeaturePreference()

        let sut = NewFeaturesPage(turnedOn: .constant([.allWeatherChart]), preference: preference)
        let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }

        assertBazelSnapshot(
            of: controller,
            as: .image(
                on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: size, traits: .init()),
                perceptualPrecision: 0.98,
                traits: UITraitCollection { traits in
                    traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                    traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                }
            ),
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }

    @Test func newFeaturesPageAtTheDefaultSizeWithEveryFeatureOff() throws {
        let size = CGSize(width: 390, height: 600)
        let preference = MockOptionalFeaturePreference()

        let sut = NewFeaturesPage(turnedOn: .constant([]), preference: preference)
        let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = .large
        window.traitOverrides.userInterfaceStyle = .light
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }

        assertBazelSnapshot(
            of: controller,
            as: .image(
                on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: size, traits: .init()),
                perceptualPrecision: 0.98,
                traits: UITraitCollection { traits in
                    traits.preferredContentSizeCategory = .large
                    traits.userInterfaceStyle = .light
                }
            ),
            named: "light-large"
        )
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func newFeaturesPageOnAnIPad(colorScheme: ColorScheme) throws {
        let size = CGSize(width: 1_194, height: 834)
        let preference = MockOptionalFeaturePreference()

        let sut = NewFeaturesPage(turnedOn: .constant([.allWeatherChart]), preference: preference)
        let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.horizontalSizeClass = .regular
        window.traitOverrides.preferredContentSizeCategory = .large
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }

        assertBazelSnapshot(
            of: controller,
            as: .image(
                on: ViewImageConfig(
                    safeArea: ViewImageConfig.iPadPro11(.landscape).safeArea,
                    size: size,
                    traits: ViewImageConfig.iPadPro11(.landscape).traits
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
