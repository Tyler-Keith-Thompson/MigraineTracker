import BazelSnapshotTesting
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Mockable
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import SettingsFeature

// The Notifications page alone, as the settings push it, so no image catches the back button
// mid-transition: a migraine's notification asking, 14 of 20 day-ahead predictions right, under the
// standard quiet hours, on an iPhone in light and dark at the smallest text size and the largest
// accessibility one, on an iPad in a regular width and on a large iPhone held sideways; and once it
// warns, with a line for each other kind logged and no quiet hours. Each window is as tall as the
// page, the hours on a 12-hour clock; the mocks are never called, as nothing is picked.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsNotificationsPageSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func notificationsPageWhileTheMainKindAsks(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let size = CGSize(width: 390, height: dynamicTypeSize.isAccessibilitySize ? 4_400 : 1_000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let scores = (0 ..< 20).map { index in
            PredictionScore(hour: start.addingTimeInterval(Double(index) * 12 * 3_600), isRight: index < 14)
        }
        let precision = DayAheadPrecision(scores: scores, calendar: calendar)
        let preference = MockMatchNotificationPreference()

        let sut = NotificationsPage(
            matchStep: .constant(.off),
            matchPreference: preference,
            precision: .read([PainKind.migraine.category: precision]),
            quietHours: .standard,
            quietHoursJustPicked: false,
            mainKind: .migraine,
            deviceName: "iPhone",
            locale: Locale(identifier: "en_US"),
            pickQuietHours: { _ in }
        )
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

    @Test(arguments: [ColorScheme.light, .dark])
    func notificationsPageOnAnIPad(colorScheme: ColorScheme) throws {
        let size = CGSize(width: 1_194, height: 834)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let scores = (0 ..< 20).map { index in
            PredictionScore(hour: start.addingTimeInterval(Double(index) * 12 * 3_600), isRight: index < 14)
        }
        let precision = DayAheadPrecision(scores: scores, calendar: calendar)
        let preference = MockMatchNotificationPreference()

        let sut = NotificationsPage(
            matchStep: .constant(.off),
            matchPreference: preference,
            precision: .read([PainKind.migraine.category: precision]),
            quietHours: .standard,
            quietHoursJustPicked: false,
            mainKind: .migraine,
            deviceName: "iPad",
            locale: Locale(identifier: "en_US"),
            pickQuietHours: { _ in }
        )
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

    @Test(arguments: [ColorScheme.light, .dark])
    func notificationsPageOnALargeIPhoneHeldSideways(colorScheme: ColorScheme) throws {
        let size = CGSize(width: 932, height: 1_000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let scores = (0 ..< 20).map { index in
            PredictionScore(hour: start.addingTimeInterval(Double(index) * 12 * 3_600), isRight: index < 14)
        }
        let precision = DayAheadPrecision(scores: scores, calendar: calendar)
        let preference = MockMatchNotificationPreference()

        let sut = NotificationsPage(
            matchStep: .constant(.off),
            matchPreference: preference,
            precision: .read([PainKind.migraine.category: precision]),
            quietHours: .standard,
            quietHoursJustPicked: false,
            mainKind: .migraine,
            deviceName: "iPhone",
            locale: Locale(identifier: "en_US"),
            pickQuietHours: { _ in }
        )
        let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
        // tools/test_host runs every simulator test inside an app, so a scene is connected.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.horizontalSizeClass = .regular
        window.traitOverrides.verticalSizeClass = .compact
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
                    safeArea: ViewImageConfig.iPhone13ProMax(.landscape).safeArea,
                    size: size,
                    traits: ViewImageConfig.iPhone13ProMax(.landscape).traits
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

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall])
    func notificationsPageOnceTheMainKindWarnsWithOtherKindsAndNoQuietHours(
        colorScheme: ColorScheme,
        dynamicTypeSize: DynamicTypeSize
    ) throws {
        let size = CGSize(width: 390, height: 1_000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let warningScores = (0 ..< 20).map { index in
            PredictionScore(hour: start.addingTimeInterval(Double(index) * 12 * 3_600), isRight: index < 19)
        }
        let askingScores = (0 ..< 5).map { index in
            PredictionScore(hour: start.addingTimeInterval(Double(index) * 12 * 3_600), isRight: index < 3)
        }
        let precisions = [
            PainKind.migraine.category: DayAheadPrecision(scores: warningScores, calendar: calendar),
            PainKind.jointPain(nil).category: DayAheadPrecision(scores: askingScores, calendar: calendar),
            PainKind.backPain.category: DayAheadPrecision(scores: [], calendar: calendar)
        ]
        let preference = MockMatchNotificationPreference()

        let sut = NotificationsPage(
            matchStep: .constant(.off),
            matchPreference: preference,
            precision: .read(precisions),
            quietHours: .none,
            quietHoursJustPicked: false,
            mainKind: .migraine,
            deviceName: "iPhone",
            locale: Locale(identifier: "en_US"),
            pickQuietHours: { _ in }
        )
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
}
