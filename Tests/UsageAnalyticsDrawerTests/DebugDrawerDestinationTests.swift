import Afluent
import DebugDrawerAnalytics
import Events
import Foundation
import Testing
import UsageAnalytics
@testable import UsageAnalyticsDrawer

// The drawer's log is the DebugDrawerAnalytics module's own, which a test can't read, so these pin
// the properties the destination hands it, each record's own.
@Suite(.timeLimit(.minutes(1)))
struct DebugDrawerDestinationTests {
    @Test func anEventsPropertiesShowByNameWithTheirValues() {
        let record = EventRecord(event: PressureUnitPicked(unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 0), sourceLocation: nil)
        let expected: [String: AnalyticsValue] = ["unit": .string("hectopascals")]

        let actual = record.drawerProperties

        #expect(actual == expected)
    }

    @Test func aBooleanShowsAsABoolean() {
        let record = EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 0), sourceLocation: nil)
        let expected: [String: AnalyticsValue] = ["enabled": .bool(true)]

        let actual = record.drawerProperties

        #expect(actual == expected)
    }

    @Test func theScreenAnEventWasTrackedOnShowsUnderScreen() {
        let untracked = EventRecord(event: SyncSwitched(enabled: false), timestamp: Date(timeIntervalSince1970: 0), sourceLocation: nil)
        var context = untracked.context
        context[ScreenKey.self] = "Settings"
        let record = EventRecord(
            event: SyncSwitched(enabled: false),
            timestamp: Date(timeIntervalSince1970: 0),
            sourceLocation: nil,
            context: context
        )
        let expected: [String: AnalyticsValue] = ["screen": .string("Settings"), "enabled": .bool(false)]

        let actual = record.drawerProperties

        #expect(actual == expected)
    }

    @Test func theDestinationTakesEveryBatch() async throws {
        let sut = DebugDrawerDestination()
        let records = [
            EventRecord(event: OnboardingEnded(outcome: .skipped, pageCount: 12), timestamp: Date(timeIntervalSince1970: 0), sourceLocation: nil)
        ]

        try await sut.receive(records).execute()
    }
}
