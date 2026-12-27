import Afluent
import BazelSnapshotTesting
import HealthService
import Mockable
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import SettingsFeature

// The medication section alone, as its page shows it, under the page's title on the surface: with no medication
// shared, as the page opens and once a tap ended so, two shared, after HealthKit couldn't ask and on a device without Health data, each in
// light and dark at the smallest and largest text sizes. Each step is one the section asks nothing
// in, so the mock is never called. The window is tall enough at both text sizes to hold the section.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewMedicationSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func medicationSectionNoneShared(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let healthService = MockHealthService()
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_400 : 560

        let sut = SettingsPageLayout(title: SettingsPage.dataAndPermissions.title) {

            MedicationSection(
                step: .constant(.noneShared),
                healthService: healthService,
                use: DataUseSwitch(isOn: true, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})
            )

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
    func medicationSectionTwoShared(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let healthService = MockHealthService()
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_400 : 560

        let sut = SettingsPageLayout(title: SettingsPage.dataAndPermissions.title) {

            MedicationSection(
                step: .constant(.shared(count: 2)),
                healthService: healthService,
                use: DataUseSwitch(isOn: true, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})
            )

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
    func medicationSectionFailed(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let healthService = MockHealthService()
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_400 : 560

        let sut = SettingsPageLayout(title: SettingsPage.dataAndPermissions.title) {

            MedicationSection(
                step: .constant(.failed(count: 0)),
                healthService: healthService,
                use: DataUseSwitch(isOn: true, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})
            )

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
    func medicationSectionListNotShown(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let healthService = MockHealthService()
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 3_400 : 760

        let sut = SettingsPageLayout(title: SettingsPage.dataAndPermissions.title) {

            MedicationSection(
                step: .constant(.listNotShown(count: 2)),
                healthService: healthService,
                use: DataUseSwitch(isOn: true, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})
            )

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
    func medicationSectionUnavailable(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let healthService = MockHealthService()
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_400 : 560

        let sut = SettingsPageLayout(title: SettingsPage.dataAndPermissions.title) {

            MedicationSection(
                step: .constant(.unavailable),
                healthService: healthService,
                use: DataUseSwitch(isOn: true, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})
            )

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

    @Test(arguments: [ColorScheme.light, .dark])
    func medicationSectionNoneSharedAfterTap(colorScheme: ColorScheme) throws {
        let healthService = MockHealthService()
        let dynamicTypeSize = DynamicTypeSize.large
        let height: CGFloat = 560

        let sut = SettingsPageLayout(title: SettingsPage.dataAndPermissions.title) {

            MedicationSection(
                step: .constant(.noneSharedAfterTap),
                healthService: healthService,
                use: DataUseSwitch(isOn: true, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})
            )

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
