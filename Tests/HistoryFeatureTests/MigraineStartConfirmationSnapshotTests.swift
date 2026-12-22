import BazelSnapshotTesting
import Foundation
import PressureTimelineModule
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import HistoryFeature

// Light and dark, at the smallest text size and the largest accessibility one, of the panel asking
// when a migraine added at 2:00 PM on Tuesday, December 15, 2026 started, moved to 2:45 PM, with
// the migraine logged at 3:30 PM named, in en_US and UTC. The panel is drawn alone, inside the
// screen's margin, at the top of a window tall enough for all of it at its text size. Each sets the
// color scheme and the text size, or the image takes the simulator's own.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct MigraineStartConfirmationSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func migraineStartConfirmationNamingAMigraineNearby(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let backdate = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 7 * 86_400, now: now)
            .moved(to: twoPM.addingTimeInterval(45 * 60))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let locale = Locale(identifier: "en_US")
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_400 : 844

        let sut = MigraineStartConfirmation(
            backdate: backdate,
            nearby: Date(timeIntervalSince1970: 1_797_348_600),
            dates: EntryDateStyles(locale: locale, calendar: calendar, timeZone: calendar.timeZone),
            isBusy: false,
            step: { _, _ in },
            add: { },
            cancel: { }
        )
        let controller = UIHostingController(
            rootView: sut
                .padding(24)
                .frame(maxHeight: .infinity, alignment: .top)
                .environment(\.locale, locale)
                .environment(\.timeZone, calendar.timeZone)
                .environment(\.calendar, calendar)
                .transaction { $0.disablesAnimations = true }
        )
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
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
