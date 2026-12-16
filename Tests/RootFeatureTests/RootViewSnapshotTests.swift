import Afluent
import BarometerService
import BazelSnapshotTesting
import DependencyInjection
import LocationService
import MigraineLog
import Mockable
import PressureHistory
import PressureUnits
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import ViewInspector
@testable import RootFeature

// The bar under each of its three screens, in light and dark, at the smallest text size and the
// largest accessibility one. Each sets the color scheme and the text size, or the image takes the
// simulator's own settings. The home screen is drawn waiting for its first reading, so no time
// shows. A person who has answered the location question goes straight to it; the test then taps
// the screen's button and waits until that screen shows.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RootViewSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func rootViewOnHome(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
            let locationService = MockLocationService()
            given(locationService).authorizationStatus.willReturn(.authorizedWhenInUse)
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.locationService.register { locationService }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.migraineLogClock.register { MockWallClock() }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }

            let sut = RootView()
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            _ = try await started.execute()
            try await sut.inspection.inspect { view in
                try view.find(button: "Home").tap()
            }
            try await sut.inspection.inspect { view in
                _ = try view.find(text: "Reading the air pressure")
            }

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
    func rootViewOnHistory(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
            let locationService = MockLocationService()
            given(locationService).authorizationStatus.willReturn(.authorizedWhenInUse)
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.locationService.register { locationService }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.migraineLogClock.register { MockWallClock() }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }

            let sut = RootView()
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            _ = try await started.execute()
            try await sut.inspection.inspect { view in
                try view.find(button: "History").tap()
            }
            let explanation = """
                Your pressure history and your migraines will show here, so you can see how the \
                pressure changed before each one.
                """
            try await sut.inspection.inspect { view in
                _ = try view.find(text: explanation)
            }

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
    func rootViewOnSettings(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
            let locationService = MockLocationService()
            given(locationService).authorizationStatus.willReturn(.authorizedWhenInUse)
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.locationService.register { locationService }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.migraineLogClock.register { MockWallClock() }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }

            let sut = RootView()
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            _ = try await started.execute()
            try await sut.inspection.inspect { view in
                try view.find(button: "Settings").tap()
            }
            try await sut.inspection.inspect { view in
                _ = try view.find(text: "Pressure unit")
            }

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
