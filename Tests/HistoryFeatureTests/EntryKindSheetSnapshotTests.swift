import BazelSnapshotTesting
import DesignSystem
import Foundation
import MigraineLog
import PainKindFeature
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import AllWeatherChart
@testable import HistoryFeature

// The sheet that changes what kind of pain an entry in "Your log" was, for a migraine, its kind shown
// chosen: light and dark, at the smallest text size and the largest accessibility one, in an
// iPhone's width; then where joint pain is, for an entry of joint pain in the knees; and in a regular
// width, the iPad's form sheet. The sheet's content is drawn alone in a window tall enough for all of
// it. Each sets the color scheme, the text size and the size class, or the image takes the
// simulator's own.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct EntryKindSheetSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func entryKindSheetForAMigraine(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 1_900 : 620

        let sut = EntryKindSheet(
            entry: MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320)),
            choice: .constant(PainKindPicker.Choice()),
            isSaving: false,
            pick: { _ in },
            cancel: { }
        )
        let controller = UIHostingController(
            rootView: sut
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color.surface)
                .environment(\.colorScheme, colorScheme)
                .environment(\.locale, Locale(identifier: "en_US"))
                .transaction { $0.disablesAnimations = true }
        )
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        window.traitOverrides.horizontalSizeClass = .compact
        window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()

        assertBazelSnapshot(
            of: controller,
            as: .image(
                on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: CGSize(width: 390, height: height), traits: .init()),
                perceptualPrecision: 0.98,
                traits: UITraitCollection { traits in
                    traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                    traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    traits.horizontalSizeClass = .compact
                }
            ),
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }

    // Joint pain's places, the knees chosen, as the entry is; the kinds' step showed joint pain chosen.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.large])
    func entryKindSheetAtWhereTheJointPainIs(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let height: CGFloat = 720

        let sut = EntryKindSheet(
            entry: MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .jointPain(.knees)),
            choice: .constant(PainKindPicker.Choice(step: .jointLocation)),
            isSaving: false,
            pick: { _ in },
            cancel: { }
        )
        let controller = UIHostingController(
            rootView: sut
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color.surface)
                .environment(\.colorScheme, colorScheme)
                .environment(\.locale, Locale(identifier: "en_US"))
                .transaction { $0.disablesAnimations = true }
        )
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        window.traitOverrides.horizontalSizeClass = .compact
        window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()

        assertBazelSnapshot(
            of: controller,
            as: .image(
                on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: CGSize(width: 390, height: height), traits: .init()),
                perceptualPrecision: 0.98,
                traits: UITraitCollection { traits in
                    traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                    traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    traits.horizontalSizeClass = .compact
                }
            ),
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }

    // In a regular width, where the sheet is a form sheet of its own width.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func entryKindSheetForAMigraineOnIPad(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 1_700 : 620

        let sut = EntryKindSheet(
            entry: MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320)),
            choice: .constant(PainKindPicker.Choice()),
            isSaving: false,
            pick: { _ in },
            cancel: { }
        )
        let controller = UIHostingController(
            rootView: sut
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color.surface)
                .environment(\.colorScheme, colorScheme)
                .environment(\.locale, Locale(identifier: "en_US"))
                .environment(\.horizontalSizeClass, .regular)
                .transaction { $0.disablesAnimations = true }
        )
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        window.traitOverrides.horizontalSizeClass = .regular
        window.frame = CGRect(x: 0, y: 0, width: 540, height: height)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()

        assertBazelSnapshot(
            of: controller,
            as: .image(
                on: ViewImageConfig(safeArea: .zero, size: CGSize(width: 540, height: height), traits: .init()),
                perceptualPrecision: 0.98,
                traits: UITraitCollection { traits in
                    traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                    traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    traits.horizontalSizeClass = .regular
                }
            ),
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }
}
