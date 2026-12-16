import Afluent
import BazelSnapshotTesting
import DependencyInjection
import LocationService
import Mockable
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import ViewInspector
@testable import LocationPermissionFeature

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LocationPermissionViewSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func locationPermissionViewExplaining(colorScheme: ColorScheme) async throws {
        try await withTestContainer {
            Container.locationService.register { MockLocationService() }

            let sut = LocationPermissionView {}
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            try await sut.inspection.inspect { view in
                _ = try view.find(button: "Allow location")
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPhone13,
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection(userInterfaceStyle: UIUserInterfaceStyle(colorScheme))
                ),
                named: "\(colorScheme)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func locationPermissionViewAsking(colorScheme: ColorScheme) async throws {
        try await withTestContainer {
            // Never answered, so the screen stays asking while it is drawn.
            let answer = SingleValueSubject<LocationAuthorizationStatus>()
            let (asked, ask) = AsyncStream.makeStream(of: Void.self)
            let mockLocationService = MockLocationService()
            given(mockLocationService).requestWhenInUseAuthorization().willProduce {
                ask.yield()
                return DeferredTask { try await answer.execute() }
            }
            Container.locationService.register { mockLocationService }

            let sut = LocationPermissionView {}
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            try await sut.inspection.inspect { view in
                try view.find(button: "Allow location").tap()
            }
            var gate = asked.makeAsyncIterator()
            await gate.next()
            try await sut.inspection.inspect { view in
                _ = try view.find(button: "Allow location")
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPhone13,
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection(userInterfaceStyle: UIUserInterfaceStyle(colorScheme))
                ),
                named: "\(colorScheme)"
            )
        }
    }

    @Test(arguments: [DynamicTypeSize.xSmall, .accessibility5])
    func locationPermissionViewWithDynamicType(dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            Container.locationService.register { MockLocationService() }

            let sut = LocationPermissionView {}
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            try await sut.inspection.inspect { view in
                _ = try view.find(button: "Allow location")
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPhone13,
                    perceptualPrecision: 0.98,
                    // The color scheme too, or the image takes the simulator's appearance, which
                    // differs from one Mac to the next.
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = .light
                    }
                ),
                named: "\(dynamicTypeSize)"
            )
        }
    }

    // The screen scrolls at the largest text size, so the iPhone's own height shows only its top. A
    // canvas tall enough for all of it shows that every line wraps and both buttons fit.
    @Test func locationPermissionViewWholeAtTheLargestTextSize() async throws {
        try await withTestContainer {
            Container.locationService.register { MockLocationService() }
            let canvas = ViewImageConfig(
                safeArea: ViewImageConfig.iPhone13.safeArea,
                size: CGSize(width: 390, height: 3_400),
                traits: ViewImageConfig.iPhone13.traits
            )

            let sut = LocationPermissionView {}
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 3_400)
            window.rootViewController = controller
            window.isHidden = false
            try await sut.inspection.inspect { view in
                _ = try view.find(button: "Allow location")
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: canvas,
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
                        traits.userInterfaceStyle = .light
                    }
                )
            )
        }
    }
}
