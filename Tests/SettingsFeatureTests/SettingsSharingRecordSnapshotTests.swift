import Afluent
import Announcements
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
// analytics client: the list of five items of every kind over two days, the detail of a usage
// event and of an export of performance data, each with its raw JSON open, an empty record, the
// list while sharing is off, and what the page says once the record is deleted, once a new anonymous ID
// is started and once a deletion failed. Days and times are in UTC and en_US.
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
            // 2026-12-18 04:00 and 03:00 UTC: an export of performance data and a feature flag check.
            let traces = SharedItem(
                id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000004")),
                destination: .axiom,
                kind: .performanceData,
                sentAt: Date(timeIntervalSince1970: 1_797_566_400),
                json: Data(#"""
                    {
                        "resource": {"app.version": "1.0 (42)", "device.family": "iPhone", "os.version": "iOS 26.2", "service.name": "Headfront"},
                        "scope": "Headfront",
                        "spans": [
                            {
                                "attributes": {"stage": "Requesting the weather"},
                                "end": "2026-12-18T03:59:00.250000000Z",
                                "kind": "internal",
                                "name": "Requesting the weather",
                                "parentSpanId": "191a1b1c1d1e1f20",
                                "spanId": "1112131415161718",
                                "start": "2026-12-18T03:59:00.000000000Z",
                                "status": "ok",
                                "traceId": "0102030405060708090a0b0c0d0e0f10"
                            },
                            {
                                "attributes": {"stage": "Filling the weather"},
                                "end": "2026-12-18T03:59:00.300000000Z",
                                "kind": "internal",
                                "name": "Filling the weather",
                                "spanId": "191a1b1c1d1e1f20",
                                "start": "2026-12-18T03:58:59.900000000Z",
                                "status": "ok",
                                "traceId": "0102030405060708090a0b0c0d0e0f10"
                            }
                        ]
                    }
                    """#.utf8)
            )
            let flags = SharedItem(
                id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000005")),
                destination: .postHog,
                kind: .flagCheck,
                sentAt: Date(timeIntervalSince1970: 1_797_562_800),
                json: Data(#"{"api_key":"phc_test","distinct_id":"8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F","geoip_disable":true}"#.utf8)
            )
            let store = MockSharingRecordStore()
            given(store).items().willProduce { DeferredTask { [event, line, traces, flags, screen] }.eraseToAnyUnitOfWork() }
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
            record.load = .read([event, line, traces, flags, screen])
            record.anonymousID = anonymousID
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 9000 : 1800

            let sut = NavigationStack {
                SharingRecordPage(
                granted: .constant(true),
                analytics: analytics,
                record: record,
                deviceName: "iPhone",
                locale: Locale(identifier: "en_US"),
                announcements: MockAnnouncementService()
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
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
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
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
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
    func performanceDataDetail(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        // 2026-12-18 04:00 UTC: one export of two spans, its values written as JSON.
        let traces = SharedItem(
            id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000004")),
            destination: .axiom,
            kind: .performanceData,
            sentAt: Date(timeIntervalSince1970: 1_797_566_400),
            json: Data(#"""
                {
                    "resource": {"app.version": "1.0 (42)", "device.family": "iPhone", "os.version": "iOS 26.2", "service.name": "Headfront"},
                    "scope": "Headfront",
                    "spans": [
                        {
                            "attributes": {"outcome": "success", "stage": "Requesting the weather"},
                            "end": "2026-12-18T03:59:00.250000000Z",
                            "kind": "internal",
                            "name": "Requesting the weather",
                            "parentSpanId": "191a1b1c1d1e1f20",
                            "spanId": "1112131415161718",
                            "start": "2026-12-18T03:59:00.000000000Z",
                            "status": "ok",
                            "traceId": "0102030405060708090a0b0c0d0e0f10"
                        },
                        {
                            "attributes": {"stage": "Filling the weather"},
                            "end": "2026-12-18T03:59:00.300000000Z",
                            "kind": "internal",
                            "name": "Filling the weather",
                            "spanId": "191a1b1c1d1e1f20",
                            "start": "2026-12-18T03:58:59.900000000Z",
                            "status": "ok",
                            "traceId": "0102030405060708090a0b0c0d0e0f10"
                        }
                    ]
                }
                """#.utf8)
        )
        let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 16000 : 3000

        let sut = NavigationStack {
            SharedItemPage(item: traces, locale: Locale(identifier: "en_US"), showsRawJSON: .constant(true))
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
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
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
                locale: Locale(identifier: "en_US"),
                announcements: MockAnnouncementService()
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
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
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
                locale: Locale(identifier: "en_US"),
                announcements: MockAnnouncementService()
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
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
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

    @Test(arguments: [
        (ColorScheme.light, DynamicTypeSize.xSmall), (.light, .accessibility5), (.dark, .xSmall), (.dark, .accessibility5), (.light, .large)
    ])
    func recordJustDeleted(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let store = MockSharingRecordStore()
            given(store)
                .items().willProduce { DeferredTask { [SharedItem]() }.eraseToAnyUnitOfWork() }
                .removeAll().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.sharingRecordStore.register { store }
            let anonymousID = UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F")
            let analytics = MockAnalyticsClient()
            given(analytics)
                .isGranted.willReturn(true)
                .anonymousID.willReturn(anonymousID)
                .startNewAnonymousID().willReturn()
            Container.analyticsClient.register { analytics }
            // The read the page starts as it shows answers the same, so the image is the same
            // whichever comes first.
            let record = SharingRecordModel()
            record.load = .read([SharedItem]())
            record.anonymousID = anonymousID
            record.deletion = .confirming
            record.delete()
            _ = await record.finishDeletion()
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 5000 : 1000

            let sut = NavigationStack {
                SharingRecordPage(
                    granted: .constant(true),
                    analytics: analytics,
                    record: record,
                    deviceName: "iPhone",
                    locale: Locale(identifier: "en_US"),
                    announcements: MockAnnouncementService()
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
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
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

    @Test(arguments: [
        (ColorScheme.light, DynamicTypeSize.xSmall), (.light, .accessibility5), (.dark, .xSmall), (.dark, .accessibility5), (.light, .large)
    ])
    func newAnonymousIDJustStarted(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            // 2026-12-18 06:00 UTC.
            let event = SharedItem(
                id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                destination: .postHog,
                kind: .usageEvent,
                sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                json: Data(#"{"event":"sync_switched"}"#.utf8)
            )
            let store = MockSharingRecordStore()
            given(store)
                .items().willProduce { DeferredTask { [event] }.eraseToAnyUnitOfWork() }
                .removeAll().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.sharingRecordStore.register { store }
            let anonymousID = UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F")
            let analytics = MockAnalyticsClient()
            given(analytics)
                .isGranted.willReturn(true)
                .anonymousID.willReturn(anonymousID)
                .startNewAnonymousID().willReturn()
            Container.analyticsClient.register { analytics }
            // The read the page starts as it shows answers the same, so the image is the same
            // whichever comes first.
            let record = SharingRecordModel()
            record.load = .read([event])
            record.anonymousID = anonymousID
            record.startNewAnonymousID(analytics: analytics)
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 6000 : 1200

            let sut = NavigationStack {
                SharingRecordPage(
                    granted: .constant(true),
                    analytics: analytics,
                    record: record,
                    deviceName: "iPhone",
                    locale: Locale(identifier: "en_US"),
                    announcements: MockAnnouncementService()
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
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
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

    @Test(arguments: [ColorScheme.light, .dark])
    func deletionFailed(colorScheme: ColorScheme) async throws {
        try await withTestContainer {
            let dynamicTypeSize = DynamicTypeSize.large
            // 2026-12-18 06:00 UTC.
            let event = SharedItem(
                id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                destination: .postHog,
                kind: .usageEvent,
                sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                json: Data(#"{"event":"sync_switched"}"#.utf8)
            )
            let store = MockSharingRecordStore()
            given(store)
                .items().willProduce { DeferredTask { [event] }.eraseToAnyUnitOfWork() }
                .removeAll().willProduce { DeferredTask { () throws in throw SharingRecordError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.sharingRecordStore.register { store }
            let anonymousID = UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F")
            let analytics = MockAnalyticsClient()
            given(analytics)
                .isGranted.willReturn(true)
                .anonymousID.willReturn(anonymousID)
                .startNewAnonymousID().willReturn()
            Container.analyticsClient.register { analytics }
            // The read the page starts as it shows answers the same, so the image is the same
            // whichever comes first.
            let record = SharingRecordModel()
            record.load = .read([event])
            record.anonymousID = anonymousID
            record.deletion = .confirming
            record.delete()
            _ = await record.finishDeletion()
            let height: CGFloat = 1200

            let sut = NavigationStack {
                SharingRecordPage(
                    granted: .constant(true),
                    analytics: analytics,
                    record: record,
                    deviceName: "iPhone",
                    locale: Locale(identifier: "en_US"),
                    announcements: MockAnnouncementService()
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
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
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
