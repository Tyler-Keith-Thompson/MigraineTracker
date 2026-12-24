import Afluent
import DependencyInjection
import Foundation
import Testing
@testable import SharingRecord

// The store in memory, as every screen resolves it until the app registers the file store; the
// crypto is real. Each item's time is measured from now, as the store reads the time as it runs.
@Suite(.timeLimit(.minutes(1)))
struct SharingRecordStoreTests {
    @Test func itemsRecordedAreReadBackNewestFirst() async throws {
        let now = Date()
        let first = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-120), json: Data(#"""
            {
                "event": "$screen"
            }
            """#.utf8))
        let second = SharedItem(destination: .axiom, kind: .logLine, sentAt: now.addingTimeInterval(-60), json: Data(#"{"level":"error"}"#.utf8))
        let third = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-30), json: Data(#"""
            {
                "event": "sync_switched"
            }
            """#.utf8))
        let expected = [third, second, first]
        var actual: [SharedItem]?

        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sut = Container.sharingRecordStore()

            try await sut.record([first]).execute()
            try await sut.record([second, third]).execute()

            actual = try await sut.items().execute()
        }

        #expect(actual == expected)
    }

    @Test func anItemRecordedAgainUnderTheSameIdentifierIsKeptOnceAsFirstRecorded() async throws {
        let now = Date()
        let id = try #require(UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
        let json = Data(#"{"event":"a"}"#.utf8)
        let first = SharedItem(id: id, destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-120), json: json)
        let again = SharedItem(id: id, destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-60), json: json)
        let other = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-30), json: Data(#"{"event":"b"}"#.utf8))
        let expected = [other, first]
        var actual: [SharedItem]?

        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sut = Container.sharingRecordStore()

            try await sut.record([first, again]).execute()
            try await sut.record([again, other]).execute()

            actual = try await sut.items().execute()
        }

        #expect(actual == expected)
    }

    @Test func aStoreThatRecordedNothingHoldsNothing() async throws {
        let expected: [SharedItem] = []
        var actual: [SharedItem]?

        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sut = Container.sharingRecordStore()

            actual = try await sut.items().execute()
        }

        #expect(actual == expected)
    }

    @Test func anItemSentMoreThan30DaysAgoIsNoLongerKept() async throws {
        let now = Date()
        let old = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-31 * 24 * 60 * 60), json: Data("{}".utf8))
        let recent = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-29 * 24 * 60 * 60), json: Data("{}".utf8))
        let expected = [recent]
        var actual: [SharedItem]?

        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sut = Container.sharingRecordStore()

            try await sut.record([old, recent]).execute()

            actual = try await sut.items().execute()
        }

        #expect(actual == expected)
    }

    // An item left out once is gone: read again, it doesn't come back ahead of the items sent at the
    // same moment that were kept.
    @Test func pastTwoThousandItemsSentAtOneMomentTheFirstRecordedIsGoneForGood() async throws {
        let sentAt = Date()
        let items = (0..<2_001).map { _ in
            SharedItem(destination: .axiom, kind: .logLine, sentAt: sentAt, json: Data("{}".utf8))
        }
        let expected = Array(items.dropFirst().reversed())
        var actual: [SharedItem]?

        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sut = Container.sharingRecordStore()

            try await sut.record(items).execute()

            actual = try await sut.items().execute()
        }

        #expect(actual == expected)
    }

    @Test func deletingForgetsEveryItem() async throws {
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: Data("{}".utf8))
        let expected: [SharedItem] = []
        var actual: [SharedItem]?

        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sut = Container.sharingRecordStore()
            try await sut.record([item]).execute()

            try await sut.removeAll().execute()

            actual = try await sut.items().execute()
        }

        #expect(actual == expected)
    }

    @Test func recordingNothingKeepsWhatWasRecorded() async throws {
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: Data("{}".utf8))
        let expected = [item]
        var actual: [SharedItem]?

        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sut = Container.sharingRecordStore()
            try await sut.record([item]).execute()

            try await sut.record([]).execute()

            actual = try await sut.items().execute()
        }

        #expect(actual == expected)
    }

    @Test func everyResolutionIsTheOneStore() async throws {
        let item = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(), json: Data("{}".utf8))
        let expected = [item]
        var actual: [SharedItem]?

        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            try await Container.sharingRecordStore().record([item]).execute()

            actual = try await Container.sharingRecordStore().items().execute()
        }

        #expect(actual == expected)
    }
}
