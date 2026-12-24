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

    // The exporter sends traces and metrics up to once a minute each and the flags are asked for
    // every 15 minutes: a month of both, beside the usage events and log lines of the month.
    @Test func aMonthOfPerformanceDataAndFlagChecksPushesOutNoUsageEventOrLogLineUnder30DaysOld() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let month = 30 * 24 * 60 * 60
        let usage = (0 ..< 1_000).map { index in
            SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-Double(index * 2_000)), json: Data())
        }
        let lines = (0 ..< 1_000).map { index in
            SharedItem(destination: .axiom, kind: .logLine, sentAt: now.addingTimeInterval(-Double(index * 2_000 + 1)), json: Data())
        }
        let performance = stride(from: 0, to: month, by: 30).map { seconds in
            SharedItem(destination: .axiom, kind: .performanceData, sentAt: now.addingTimeInterval(-Double(seconds)), json: Data())
        }
        let flags = stride(from: 0, to: month, by: 15 * 60).map { seconds in
            SharedItem(destination: .postHog, kind: .flagCheck, sentAt: now.addingTimeInterval(-Double(seconds)), json: Data())
        }
        let expectedUsageAndLines = Set((usage + lines).map(\.id))
        let expectedPerformance = Set(performance.prefix(200).map(\.id))
        let expectedFlags = Set(flags.map(\.id))

        let actual = SharingRecordRetention.kept(performance + usage + flags + lines, now: now)

        #expect(Set(actual.filter { $0.kind == .usageEvent || $0.kind == .logLine }.map(\.id)) == expectedUsageAndLines)
        #expect(Set(actual.filter { $0.kind == .performanceData }.map(\.id)) == expectedPerformance)
        #expect(Set(actual.filter { $0.kind == .flagCheck }.map(\.id)) == expectedFlags)
    }

    @Test func pastTwoHundredSendsOfPerformanceDataTheOldestGo() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let items = (0 ..< 201).map { index in
            SharedItem(destination: .axiom, kind: .performanceData, sentAt: now.addingTimeInterval(Double(index - 201)), json: Data())
        }
        let expected = Array(items.dropFirst().reversed())

        let actual = SharingRecordRetention.kept(items, now: now)

        #expect(actual == expected)
    }

    @Test func pastThreeThousandFlagChecksTheOldestGo() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let items = (0 ..< 3_001).map { index in
            SharedItem(destination: .postHog, kind: .flagCheck, sentAt: now.addingTimeInterval(Double(index - 3_001)), json: Data())
        }
        let expected = Array(items.dropFirst().reversed())

        let actual = SharingRecordRetention.kept(items, now: now)

        #expect(actual == expected)
    }

    @Test func usageEventsAndLogLinesShareTheirCap() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let lines = (0 ..< 1_000).map { index in
            SharedItem(destination: .axiom, kind: .logLine, sentAt: now.addingTimeInterval(Double(index - 3_000)), json: Data())
        }
        let usage = (0 ..< 1_001).map { index in
            SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(Double(index - 1_001)), json: Data())
        }
        let expected = Array((lines.dropFirst() + usage).reversed())

        let actual = SharingRecordRetention.kept(lines + usage, now: now)

        #expect(actual == expected)
    }

    @Test func noItemsKeepNothing() {
        let expected: [SharedItem] = []

        let actual = SharingRecordRetention.kept([], now: Date(timeIntervalSince1970: 1_798_000_000))

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message. Times are drawn
    // around the 30-day edge, a few of them equal, of every kind, and the caps are met by drawing up to
    // 4,400 items, about half of them usage events and log lines.
    @Test("What the record keeps is what a plain filter and sort keep", .tags(.randomized))
    func whatTheRecordKeepsIsWhatAPlainFilterAndSortKeep() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let maximumAge: TimeInterval = 30 * 24 * 60 * 60
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 4_400)
            let items = (0 ..< count).map { index in
                let offset = Double(generator.integer(in: -40 ... 2)) * 24 * 60 * 60 + Double(generator.integer(in: 0 ... 3))
                let kind = SharedItem.Kind.allCases[generator.integer(in: 0 ... SharedItem.Kind.allCases.count - 1)]
                return SharedItem(destination: .postHog, kind: kind, sentAt: now.addingTimeInterval(offset), json: Data(String(index).utf8))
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
            // Then the first of each cap: 2,000 usage events and log lines together, 200 sends of
            // performance data, 3,000 flag checks.
            var counts: [String: Int] = [:]
            var expected: [SharedItem] = []
            for (_, item) in reference {
                let pool = item.kind == .logLine ? "usageEvent" : item.kind.rawValue
                let cap = ["usageEvent": 2_000, "performanceData": 200, "flagCheck": 3_000][pool] ?? 0
                counts[pool, default: 0] += 1
                if counts[pool, default: 0] <= cap {
                    expected.append(item)
                }
            }

            let actual = SharingRecordRetention.kept(items, now: now)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
