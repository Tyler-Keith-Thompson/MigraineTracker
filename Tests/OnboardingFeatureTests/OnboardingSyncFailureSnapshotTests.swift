import BazelSnapshotTesting
import DesignSystem
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import OnboardingFeature

// The sync page once sync couldn't be turned off, on an iPhone and an iPad, light and dark, at the
// smallest text size and the largest accessibility one. The page is a function of its step, so it is
// drawn alone; OnboardingViewSyncFailureTests.swift reaches the step through the onboarding.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingSyncFailureSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func syncStillOn(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        // Tall enough at the largest size for the words and the buttons after them.
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 3_000 : 844

        let sut = PermissionPageView(page: .sync(deviceName: "iPhone"), step: .notTurnedOff) {
        } onContinue: {
        } onNotNow: {
        } onSkip: {
        }

        assertBazelSnapshot(
            of: UIHostingController(rootView: sut.background(Color.surface).tint(Color.front)),
            as: .image(
                on: ViewImageConfig(
                    safeArea: ViewImageConfig.iPhone13.safeArea,
                    size: CGSize(width: 390, height: height),
                    traits: ViewImageConfig.iPhone13.traits
                ),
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
    func syncStillOnOnAnIPad(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        let sut = PermissionPageView(page: .sync(deviceName: "iPad"), step: .notTurnedOff) {
        } onContinue: {
        } onNotNow: {
        } onSkip: {
        }

        assertBazelSnapshot(
            of: UIHostingController(rootView: sut.background(Color.surface).tint(Color.front)),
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
