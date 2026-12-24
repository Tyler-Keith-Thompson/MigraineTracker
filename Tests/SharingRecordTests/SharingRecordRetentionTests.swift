import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
@testable import SharingRecord
import Testing

// The rule of what the record keeps. 1_798_000_000 is 2026-12-23T04:26:40Z.
@Suite
struct SharingRecordRetentionTests {
    @Test func anItemSentExactly30DaysAgoIsKeptAndOneASecondOlderIsNot() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let edge = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-30 * 24 * 60 * 60), json: Data())
        let older = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-30 * 24 * 60 * 60 - 1), json: Data())
        let expected = [edge]

        let actual = SharingRecordRetention.kept([older, edge], now: now)

        #expect(actual == expected)
    }

    // The device's clock may have moved back since an item was sent.
    @Test func anItemSentAfterNowIsKeptFirst() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let ahead = SharedItem(destination: .axiom, kind: .logLine, sentAt: now.addingTimeInterval(60), json: Data())
        let behind = SharedItem(destination: .axiom, kind: .logLine, sentAt: now.addingTimeInterval(-60), json: Data())
        let expected = [ahead, behind]

        let actual = SharingRecordRetention.kept([behind, ahead], now: now)

        #expect(actual == expected)
    }

    @Test func ofItemsSentAtOneMomentTheOneRecordedLaterComesFirst() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let first = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now, json: Data("1".utf8))
        let second = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now, json: Data("2".utf8))
        let expected = [second, first]

        let actual = SharingRecordRetention.kept([first, second], now: now)

        #expect(actual == expected)
    }

    @Test func pastTwoThousandItemsTheOldestGo() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let items = (0 ..< 2_001).map { index in
            SharedItem(destination: .axiom, kind: .logLine, sentAt: now.addingTimeInterval(Double(index - 2_001)), json: Data())
        }
        let expected = Array(items.dropFirst().reversed())

        let actual = SharingRecordRetention.kept(items, now: now)

        #expect(actual.count == 2_000)
        #expect(actual == expected)
    }

    @Test func noItemsKeepNothing() {
        let expected: [SharedItem] = []

        let actual = SharingRecordRetention.kept([], now: Date(timeIntervalSince1970: 1_798_000_000))

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message. Times are drawn
    // around the 30-day edge, a few of them equal, and the cap is met by drawing up to 2,100 items.
    @Test("What the record keeps is what a plain filter and sort keep", .tags(.randomized))
    func whatTheRecordKeepsIsWhatAPlainFilterAndSortKeep() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let maximumAge: TimeInterval = 30 * 24 * 60 * 60
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 2_100)
            let items = (0 ..< count).map { index in
                let offset = Double(generator.integer(in: -40 ... 2)) * 24 * 60 * 60 + Double(generator.integer(in: 0 ... 3))
                return SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(offset), json: Data(String(index).utf8))
            }
            // The reference: keep what is young enough, then newest first, later recorded first on a
            // tie, then the first 2,000.
            var reference: [(index: Int, item: SharedItem)] = []
            for (index, item) in items.enumerated() where now.timeIntervalSince(item.sentAt) <= maximumAge {
                reference.append((index, item))
            }
            reference.sort { first, second in
                if first.item.sentAt == second.item.sentAt {
                    return first.index > second.index
                }
                return first.item.sentAt > second.item.sentAt
            }
            let expected = Array(reference.prefix(2_000).map(\.item))

            let actual = SharingRecordRetention.kept(items, now: now)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
