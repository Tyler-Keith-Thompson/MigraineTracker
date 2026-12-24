import Afluent
import BazelSnapshotTesting
import DependencyInjection
import Foundation
import Mockable
import SharingRecord
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import UsageAnalytics
@testable import SettingsFeature

// The record of what Headfront shared, each page rendered alone in a navigation stack as its push
// shows it, in light and dark at the smallest and largest text sizes, over a mocked record and
// analytics client: the list of three items over two days, the detail of one with its raw JSON
// open, an empty record, and the list while sharing is off. Days and times are in UTC and en_US.
// Each window is tall enough to hold the whole page.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsSharingRecordSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func recordList(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            // 2026-12-18 06:00 and 05:00 UTC, then 2026-12-17 00:00 UTC, newest first.
            let event = SharedItem(
                id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                destination: .postHog,
                kind: .usageEvent,
                sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                json: Data(#"""
                    {
                        "distinct_id": "8b1e2d44-5f3a-4c6b-9d7e-0a1b2c3d4e5f",
                        "event": "sync_switched",
                        "properties": {
                            "$app_version": "1.0",
                            "$geoip_disable": true,
                            "$lib": "headfront-traffluent",
                            "$os_name": "iOS",
                            "$os_version": "26.2",
                            "$process_person_profile": false,
                            "$screen_name": "Settings",
                            "$session_id": "0193a5b2-7c00-7d3e-8f10-112233445566",
                            "enabled": true
                        },
                        "timestamp": "2026-12-18T06:00:00.000Z",
                        "uuid": "11111111-2222-4333-8444-555555555555"
                    }
                    """#.utf8)
            )
            let line = SharedItem(
                id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002")),
                destination: .axiom,
                kind: .logLine,
                sentAt: Date(timeIntervalSince1970: 1_797_570_000),
                json: Data(#"""
                    {
                        "_time": "2026-12-18T05:00:00.000Z",
                        "appVersion": "1.0 (42)",
                        "category": "DeviceSync",
                        "deviceFamily": "iPhone",
                        "level": "error",
                        "message": "A pass failed: <private>",
                        "osVersion": "iOS 26.2",
                        "subsystem": "CloudSync"
                    }
                    """#.utf8)
            )
            let screen = SharedItem(
                id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000003")),
                destination: .postHog,
                kind: .usageEvent,
                sentAt: Date(timeIntervalSince1970: 1_797_465_600),
                json: Data(#"""
                    {
                        "distinct_id": "8b1e2d44-5f3a-4c6b-9d7e-0a1b2c3d4e5f",
                        "event": "$screen",
                        "properties": {
                            "$screen_name": "Home"
                        },
                        "timestamp": "2026-12-17T00:00:00.000Z",
                        "uuid": "66666666-7777-4888-8999-aaaaaaaaaaaa"
                    }
                    """#.utf8)
            )
            let store = MockSharingRecordStore()
            given(store).items().willProduce { DeferredTask { [event, line, screen] }.eraseToAnyUnitOfWork() }
            Container.sharingRecordStore.register { store }
            let anonymousID = UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F")
            let analytics = MockAnalyticsClient()
            given(analytics)
                .isGranted.willReturn(true)
                .anonymousID.willReturn(anonymousID)
            Container.analyticsClient.register { analytics }
            // The read the page starts as it shows answers the same, so the image is the same
            // whichever comes first.
            let record = SharingRecordModel()
            record.load = .read([event, line, screen])
            record.anonymousID = anonymousID
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 7000 : 1500

            let sut = NavigationStack {
                SharingRecordPage(
                granted: .constant(true),
                analytics: analytics,
                record: record,
                deviceName: "iPhone",
                locale: Locale(identifier: "en_US")
            )
            }
            let controller = UIHostingController(
                // In the environment as well as the traits, as a stack on screen takes its colors and
                // text size from the environment rather than the snapshot's traits.
                rootView: sut
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
                    .tint(Color.front)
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

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func itemDetail(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        // 2026-12-18 06:00 UTC.
        let event = SharedItem(
            id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
            destination: .postHog,
            kind: .usageEvent,
            sentAt: Date(timeIntervalSince1970: 1_797_573_600),
            json: Data(#"""
                {
                    "distinct_id": "8b1e2d44-5f3a-4c6b-9d7e-0a1b2c3d4e5f",
                    "event": "sync_switched",
                    "properties": {
                        "$app_version": "1.0",
                        "$geoip_disable": true,
                        "$lib": "headfront-traffluent",
                        "$os_name": "iOS",
                        "$os_version": "26.2",
                        "$process_person_profile": false,
                        "$screen_name": "Settings",
                        "$session_id": "0193a5b2-7c00-7d3e-8f10-112233445566",
                        "enabled": true
                    },
                    "timestamp": "2026-12-18T06:00:00.000Z",
                    "uuid": "11111111-2222-4333-8444-555555555555"
                }
                """#.utf8)
        )
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 12000 : 2000

        let sut = NavigationStack {
            SharedItemPage(item: event, locale: Locale(identifier: "en_US"), showsRawJSON: .constant(true))
        }
        let controller = UIHostingController(
            // In the environment as well as the traits, as a stack on screen takes its colors and
            // text size from the environment rather than the snapshot's traits.
            rootView: sut
                .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                .environment(\.colorScheme, colorScheme)
                .environment(\.dynamicTypeSize, dynamicTypeSize)
                .tint(Color.front)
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

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func emptyRecord(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            let store = MockSharingRecordStore()
            given(store).items().willProduce { DeferredTask { [SharedItem]() }.eraseToAnyUnitOfWork() }
            Container.sharingRecordStore.register { store }
            let anonymousID = UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F")
            let analytics = MockAnalyticsClient()
            given(analytics)
                .isGranted.willReturn(true)
                .anonymousID.willReturn(anonymousID)
            Container.analyticsClient.register { analytics }
            // The read the page starts as it shows answers the same, so the image is the same
            // whichever comes first.
            let record = SharingRecordModel()
            record.load = .read([SharedItem]())
            record.anonymousID = anonymousID
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 5000 : 1000

            let sut = NavigationStack {
                SharingRecordPage(
                granted: .constant(true),
                analytics: analytics,
                record: record,
                deviceName: "iPhone",
                locale: Locale(identifier: "en_US")
            )
            }
            let controller = UIHostingController(
                // In the environment as well as the traits, as a stack on screen takes its colors and
                // text size from the environment rather than the snapshot's traits.
                rootView: sut
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
                    .tint(Color.front)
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

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func recordWhileSharingIsOff(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            // 2026-12-18 06:00 and 05:00 UTC, then 2026-12-17 00:00 UTC, newest first.
            let event = SharedItem(
                id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                destination: .postHog,
                kind: .usageEvent,
                sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                json: Data(#"""
                    {
                        "distinct_id": "8b1e2d44-5f3a-4c6b-9d7e-0a1b2c3d4e5f",
                        "event": "sync_switched",
                        "properties": {
                            "$app_version": "1.0",
                            "$geoip_disable": true,
                            "$lib": "headfront-traffluent",
                            "$os_name": "iOS",
                            "$os_version": "26.2",
                            "$process_person_profile": false,
                            "$screen_name": "Settings",
                            "$session_id": "0193a5b2-7c00-7d3e-8f10-112233445566",
                            "enabled": true
                        },
                        "timestamp": "2026-12-18T06:00:00.000Z",
                        "uuid": "11111111-2222-4333-8444-555555555555"
                    }
                    """#.utf8)
            )
            let line = SharedItem(
                id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002")),
                destination: .axiom,
                kind: .logLine,
                sentAt: Date(timeIntervalSince1970: 1_797_570_000),
                json: Data(#"""
                    {
                        "_time": "2026-12-18T05:00:00.000Z",
                        "appVersion": "1.0 (42)",
                        "category": "DeviceSync",
                        "deviceFamily": "iPhone",
                        "level": "error",
                        "message": "A pass failed: <private>",
                        "osVersion": "iOS 26.2",
                        "subsystem": "CloudSync"
                    }
                    """#.utf8)
            )
            let screen = SharedItem(
                id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000003")),
                destination: .postHog,
                kind: .usageEvent,
                sentAt: Date(timeIntervalSince1970: 1_797_465_600),
                json: Data(#"""
                    {
                        "distinct_id": "8b1e2d44-5f3a-4c6b-9d7e-0a1b2c3d4e5f",
                        "event": "$screen",
                        "properties": {
                            "$screen_name": "Home"
                        },
                        "timestamp": "2026-12-17T00:00:00.000Z",
                        "uuid": "66666666-7777-4888-8999-aaaaaaaaaaaa"
                    }
                    """#.utf8)
            )
            let store = MockSharingRecordStore()
            given(store).items().willProduce { DeferredTask { [event, line, screen] }.eraseToAnyUnitOfWork() }
            Container.sharingRecordStore.register { store }
            let anonymousID = UUID?.none
            let analytics = MockAnalyticsClient()
            given(analytics)
                .isGranted.willReturn(false)
                .anonymousID.willReturn(anonymousID)
            Container.analyticsClient.register { analytics }
            // The read the page starts as it shows answers the same, so the image is the same
            // whichever comes first.
            let record = SharingRecordModel()
            record.load = .read([event, line, screen])
            record.anonymousID = anonymousID
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 7000 : 1500

            let sut = NavigationStack {
                SharingRecordPage(
                granted: .constant(false),
                analytics: analytics,
                record: record,
                deviceName: "iPhone",
                locale: Locale(identifier: "en_US")
            )
            }
            let controller = UIHostingController(
                // In the environment as well as the traits, as a stack on screen takes its colors and
                // text size from the environment rather than the snapshot's traits.
                rootView: sut
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
                    .tint(Color.front)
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
}
