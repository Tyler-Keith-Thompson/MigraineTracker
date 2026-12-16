import BazelSnapshotTesting
import DependencyInjection
import Mockable
import PressureUnits
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import SettingsFeature

// Each unit picked, in light and dark, at the smallest text size and the largest accessibility
// one. Each sets the color scheme and the text size, or the image takes the simulator's own
// settings. The screen starts no work, so it is drawn as soon as it is hosted.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func settingsViewWithInchesOfMercury(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }

            let sut = SettingsView()
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPhone13,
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

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func settingsViewWithHectopascals(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.hectopascals)
            Container.pressureUnitPreference.register { unitPreference }

            let sut = SettingsView()
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPhone13,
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
}
