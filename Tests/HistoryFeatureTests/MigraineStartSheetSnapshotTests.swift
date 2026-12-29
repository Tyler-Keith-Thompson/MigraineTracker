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

// Light and dark, at the smallest text size and the largest accessibility one, of the sheet that
// moves the start of a migraine added at 2:00 PM on Tuesday, December 15, 2026, its wheel at
// 2:45 PM, in en_US and UTC. The sheet's content is drawn alone in a window an iPhone's width and
// tall enough for all of it. Each sets the color scheme and the text size, or the image takes the
// simulator's own.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct MigraineStartSheetSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func migraineStartSheetAtAQuarterToThree(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let backdate = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
            .moved(to: twoPM.addingTimeInterval(45 * 60))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let locale = Locale(identifier: "en_US")
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_000 : 700

        let sut = MigraineStartSheet(
            kind: .migraine,
            purpose: .change,
            range: backdate.range,
            start: .constant(backdate.start),
            isSaving: false,
            dates: EntryDateStyles(locale: locale, calendar: calendar, timeZone: calendar.timeZone),
            save: { },
            cancel: { }
        )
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
        window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        // The wheel lays its columns out with the window's first pass, which the image waits for.
        window.layoutIfNeeded()

        assertBazelSnapshot(
            of: controller,
            // Drawn from the window rather than the layers: a layer's render leaves out the wheel's 3D
            // turn, so every column's rows land on top of each other.
            as: .image(
                on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: CGSize(width: 390, height: height), traits: .init()),
                drawHierarchyInKeyWindow: true,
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
    func migraineStartSheetAtAQuarterToThreeOnIPad(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let backdate = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
            .moved(to: twoPM.addingTimeInterval(45 * 60))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let locale = Locale(identifier: "en_US")
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 620 : 620

        let sut = MigraineStartSheet(
            kind: .migraine,
            purpose: .change,
            range: backdate.range,
            start: .constant(backdate.start),
            isSaving: false,
            dates: EntryDateStyles(locale: locale, calendar: calendar, timeZone: calendar.timeZone),
            save: { },
            cancel: { }
        )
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
        window.frame = CGRect(x: 0, y: 0, width: 540, height: height)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        // The wheel lays its columns out with the window's first pass, which the image waits for.
        window.layoutIfNeeded()

        assertBazelSnapshot(
            of: controller,
            // Drawn from the window rather than the layers: a layer's render leaves out the wheel's 3D
            // turn, so every column's rows land on top of each other.
            as: .image(
                on: ViewImageConfig(safeArea: .zero, size: CGSize(width: 540, height: height), traits: .init()),
                drawHierarchyInKeyWindow: true,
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
