import BazelSnapshotTesting
import CalendarService
import HealthService
import Mockable
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import SettingsFeature

// The Data and permissions page alone, as the settings push it, once the calendar, Health and two
// medications are granted: every switch on, each with its "Remove access" link, and every switch
// off, each with where to remove the access for good and the button that opens there. On an iPhone
// in light and dark at the smallest text size and the largest accessibility one, on an iPad in a
// regular width, and on a large iPhone held sideways, each window as tall as the page. The page
// alone rather than pushed from the list, so no image catches the back button mid-transition; the
// mocks are never called, as each step is one the page asks nothing in.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewDataUseSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func dataPageWithTheSwitchesOn(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let size = CGSize(width: 390, height: dynamicTypeSize.isAccessibilitySize ? 8_000 : 1_100)
        let calendarService = MockCalendarService()
        let healthService = MockHealthService()
        // Each control's action is the settings' own, which these images never run.
        let use = DataUseSwitch(isOn: true, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})

        let sut = DataAndPermissionsPage(
            calendarStep: .constant(.allowed),
            healthStep: .constant(.inUse),
            medicationStep: .constant(.shared(count: 2)),
            calendarService: calendarService,
            healthService: healthService,
            deviceName: "iPhone",
            calendarUse: use,
            healthUse: use,
            medicationUse: use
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

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func dataPageWithTheSwitchesOff(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let size = CGSize(width: 390, height: dynamicTypeSize.isAccessibilitySize ? 8_000 : 1_100)
        let calendarService = MockCalendarService()
        let healthService = MockHealthService()
        // Each control's action is the settings' own, which these images never run.
        let use = DataUseSwitch(isOn: false, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})

        let sut = DataAndPermissionsPage(
            calendarStep: .constant(.allowed),
            healthStep: .constant(.inUse),
            medicationStep: .constant(.shared(count: 2)),
            calendarService: calendarService,
            healthService: healthService,
            deviceName: "iPhone",
            calendarUse: use,
            healthUse: use,
            medicationUse: use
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
    func dataPageWithTheSwitchesOnOnAnIPad(colorScheme: ColorScheme) throws {
        let size = CGSize(width: 1_194, height: 1_000)
        let calendarService = MockCalendarService()
        let healthService = MockHealthService()
        // Each control's action is the settings' own, which these images never run.
        let use = DataUseSwitch(isOn: true, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})

        let sut = DataAndPermissionsPage(
            calendarStep: .constant(.allowed),
            healthStep: .constant(.inUse),
            medicationStep: .constant(.shared(count: 2)),
            calendarService: calendarService,
            healthService: healthService,
            deviceName: "iPad",
            calendarUse: use,
            healthUse: use,
            medicationUse: use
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
    func dataPageWithTheSwitchesOffOnAnIPad(colorScheme: ColorScheme) throws {
        let size = CGSize(width: 1_194, height: 1_000)
        let calendarService = MockCalendarService()
        let healthService = MockHealthService()
        // Each control's action is the settings' own, which these images never run.
        let use = DataUseSwitch(isOn: false, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})

        let sut = DataAndPermissionsPage(
            calendarStep: .constant(.allowed),
            healthStep: .constant(.inUse),
            medicationStep: .constant(.shared(count: 2)),
            calendarService: calendarService,
            healthService: healthService,
            deviceName: "iPad",
            calendarUse: use,
            healthUse: use,
            medicationUse: use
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
    func dataPageWithTheSwitchesOnOnALargeIPhoneHeldSideways(colorScheme: ColorScheme) throws {
        // As tall as the page, as wide as a 6.7-inch iPhone held sideways.
        let size = CGSize(width: 932, height: 1_100)
        let calendarService = MockCalendarService()
        let healthService = MockHealthService()
        // Each control's action is the settings' own, which these images never run.
        let use = DataUseSwitch(isOn: true, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})

        let sut = DataAndPermissionsPage(
            calendarStep: .constant(.allowed),
            healthStep: .constant(.inUse),
            medicationStep: .constant(.shared(count: 2)),
            calendarService: calendarService,
            healthService: healthService,
            deviceName: "iPhone",
            calendarUse: use,
            healthUse: use,
            medicationUse: use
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

    @Test(arguments: [ColorScheme.light, .dark])
    func dataPageWithTheSwitchesOffOnALargeIPhoneHeldSideways(colorScheme: ColorScheme) throws {
        // As tall as the page, as wide as a 6.7-inch iPhone held sideways.
        let size = CGSize(width: 932, height: 1_100)
        let calendarService = MockCalendarService()
        let healthService = MockHealthService()
        // Each control's action is the settings' own, which these images never run.
        let use = DataUseSwitch(isOn: false, showsRemoval: .constant(false), opensRemoval: true, flip: {}, openRemoval: {})

        let sut = DataAndPermissionsPage(
            calendarStep: .constant(.allowed),
            healthStep: .constant(.inUse),
            medicationStep: .constant(.shared(count: 2)),
            calendarService: calendarService,
            healthService: healthService,
            deviceName: "iPhone",
            calendarUse: use,
            healthUse: use,
            medicationUse: use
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
}
