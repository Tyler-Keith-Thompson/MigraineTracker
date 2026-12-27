import Afluent
import BazelSnapshotTesting
import CloudSync
import DependencyInjection
import Mockable
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import SettingsFeature

// The sync section alone, as its page shows it, under the page's title on the surface: before any pass has ended
// (its pass waiting on a subject no test sends), syncing, turned off, with no iCloud account and
// with iCloud full, each in light and dark at the smallest and largest text sizes. The window is
// tall enough at both text sizes to hold the section.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewSyncSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func syncSectionChecking(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let never = SingleValueSubject<Void>()
        let deviceSync = MockDeviceSync()
        given(deviceSync).statusUpdates().willProduce { AsyncStream { _ in } }
        given(deviceSync).run().willProduce {
            DeferredTask<SyncStatus> {
                try await never.execute()
                return .syncing
            }.eraseToAnyUnitOfWork()
        }
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_300 : 560

        let sut = SettingsPageLayout(title: SettingsPage.sync.title) {

            SyncSection(step: .constant(.checking), deviceSync: deviceSync, deviceName: "iPhone")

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
    func syncSectionSyncing(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let deviceSync = MockDeviceSync()
        given(deviceSync).statusUpdates().willProduce { AsyncStream { _ in } }
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_300 : 560

        let sut = SettingsPageLayout(title: SettingsPage.sync.title) {

            SyncSection(step: .constant(.settled(.syncing)), deviceSync: deviceSync, deviceName: "iPhone")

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
    func syncSectionOff(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let deviceSync = MockDeviceSync()
        given(deviceSync).statusUpdates().willProduce { AsyncStream { _ in } }
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_300 : 560

        let sut = SettingsPageLayout(title: SettingsPage.sync.title) {

            SyncSection(step: .constant(.settled(.off)), deviceSync: deviceSync, deviceName: "iPhone")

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
    func syncSectionWithNoICloudAccount(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let deviceSync = MockDeviceSync()
        given(deviceSync).statusUpdates().willProduce { AsyncStream { _ in } }
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_300 : 560

        let sut = SettingsPageLayout(title: SettingsPage.sync.title) {

            SyncSection(step: .constant(.settled(.noAccount)), deviceSync: deviceSync, deviceName: "iPhone")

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
    func syncSectionWithICloudFull(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let deviceSync = MockDeviceSync()
        given(deviceSync).statusUpdates().willProduce { AsyncStream { _ in } }
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_300 : 560

        let sut = SettingsPageLayout(title: SettingsPage.sync.title) {

            SyncSection(step: .constant(.settled(.notSyncing(.iCloudFull))), deviceSync: deviceSync, deviceName: "iPhone")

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
