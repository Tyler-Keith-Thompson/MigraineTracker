import BazelSnapshotTesting
import DesignSystem
import Foundation
import MigraineLog
import PressureTimelineModule
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import AllWeatherChart
@testable import HistoryFeature

// Light and dark, at the smallest text size and the largest accessibility one, of the callout that
// says a migraine was added at 2:45 PM, naming one logged at 3:30 PM, with Undo and Change time, in
// en_US and UTC. It is drawn alone at the width it takes over an iPhone's chart (the whole chart's
// at the accessibility sizes), at the top of a window tall enough for it. Each sets the color
// scheme and the text size, or the image takes the simulator's own.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct AddedMigraineCalloutSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func addedMigraineCalloutNamingAMigraineNearby(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let locale = Locale(identifier: "en_US")
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 1_100 : 320

        let sut = AddedMigraineCallout(
            words: "Migraine added at 2:45\u{202F}PM",
            nearby: "You logged one at 3:30\u{202F}PM.",
            undo: { },
            changeTime: { },
            isBusy: false,
            changeFailure: nil,
            close: { }
        )
        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 288)
        let controller = UIHostingController(
            rootView: sut
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color.surface)
                .environment(\.colorScheme, colorScheme)
                .environment(\.locale, locale)
                .environment(\.timeZone, calendar.timeZone)
                .environment(\.calendar, calendar)
                .transaction { $0.disablesAnimations = true }
        )
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        window.traitOverrides.horizontalSizeClass = .compact
        window.traitOverrides.verticalSizeClass = .regular
        window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        // The wheel lays its columns out with the window's first pass, which the image waits for.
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

    // In a regular width, where the callout is at most 288 points (scaled) and the sheet a form
    // sheet of its own width.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.large])
    func addedMigraineCalloutNamingAMigraineNearbyOnIPad(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let locale = Locale(identifier: "en_US")
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 320 : 320

        let sut = AddedMigraineCallout(
            words: "Migraine added at 2:45\u{202F}PM",
            nearby: "You logged one at 3:30\u{202F}PM.",
            undo: { },
            changeTime: { },
            isBusy: false,
            changeFailure: nil,
            close: { }
        )
        .frame(maxWidth: 288)
        let controller = UIHostingController(
            rootView: sut
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color.surface)
                .environment(\.colorScheme, colorScheme)
                .environment(\.locale, locale)
                .environment(\.timeZone, calendar.timeZone)
                .environment(\.calendar, calendar)
                .transaction { $0.disablesAnimations = true }
        )
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        window.traitOverrides.horizontalSizeClass = .regular
        window.traitOverrides.verticalSizeClass = .regular
        window.frame = CGRect(x: 0, y: 0, width: 540, height: height)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        // The wheel lays its columns out with the window's first pass, which the image waits for.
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
