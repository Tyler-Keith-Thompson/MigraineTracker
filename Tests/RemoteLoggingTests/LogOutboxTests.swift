import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
@testable import RemoteLogging
import Sampling
import Testing

// 1_797_465_600 is 2026-12-17T00:00Z.
@Suite(.timeLimit(.minutes(1)))
struct LogOutboxTests {
    @Test func entriesAreKeptOldestFirstAfterThoseAlreadyHeld() {
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let now = Date(timeIntervalSince1970: 1_797_465_600)
        let entries = (0 ..< 3).map { index in
            RemoteLogEntry(
                date: now.addingTimeInterval(Double(index - 3)),
                level: .error,
                subsystem: "CloudSync",
                category: "DeviceSync",
                message: "Entry \(index)",
                context: context
            )
        }
        let expected = entries

        let actual = LogOutbox().appending(Array(entries.prefix(1)), now: now).appending(Array(entries.dropFirst()), now: now).entries

        #expect(actual == expected)
    }

    @Test func pastAThousandEntriesTheOldestAreDropped() {
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let now = Date(timeIntervalSince1970: 1_797_465_600)
        let entries = (0 ..< 1_002).map { index in
            RemoteLogEntry(
                date: now.addingTimeInterval(Double(index - 1_002)),
                level: .error,
                subsystem: "CloudSync",
                category: "DeviceSync",
                message: "Entry \(index)",
                context: context
            )
        }
        let expected = Array(entries.dropFirst(2))

        let actual = LogOutbox().appending(Array(entries.prefix(500)), now: now).appending(Array(entries.dropFirst(500)), now: now).entries

        #expect(actual == expected)
    }

    @Test func aThousandEntriesAreAllKept() {
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let now = Date(timeIntervalSince1970: 1_797_465_600)
        let entries = (0 ..< 1_000).map { index in
            RemoteLogEntry(
                date: now.addingTimeInterval(Double(index - 1_000)),
                level: .error,
                subsystem: "CloudSync",
                category: "DeviceSync",
                message: "Entry \(index)",
                context: context
            )
        }
        let expectedCount = 1_000

        let actual = LogOutbox().appending(entries, now: now).entries.count

        #expect(actual == expectedCount)
    }

    @Test func anEntryMadeMoreThanADayBeforeNowIsDroppedAndOneADayOldKept() {
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let now = Date(timeIntervalSince1970: 1_797_465_600)
        let tooOld = RemoteLogEntry(
            date: now.addingTimeInterval(-86_400.001),
            level: .error,
            subsystem: "CloudSync",
            category: "DeviceSync",
            message: "Too old",
            context: context
        )
        let dayOld = RemoteLogEntry(
            date: now.addingTimeInterval(-86_400),
            level: .error,
            subsystem: "CloudSync",
            category: "DeviceSync",
            message: "A day old",
            context: context
        )
        let expected = [dayOld]

        let actual = LogOutbox().appending([tooOld, dayOld], now: now).entries

        #expect(actual == expected)
    }

    @Test func entriesHeldAgeOutWhenMoreAreAdded() {
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let start = Date(timeIntervalSince1970: 1_797_465_600)
        let first = RemoteLogEntry(date: start, level: .error, subsystem: "CloudSync", category: "DeviceSync", message: "First", context: context)
        let later = RemoteLogEntry(
            date: start.addingTimeInterval(90_000),
            level: .error,
            subsystem: "CloudSync",
            category: "DeviceSync",
            message: "Later",
            context: context
        )
        let expected = [later]

        let actual = LogOutbox().appending([first], now: start).appending([later], now: start.addingTimeInterval(90_000)).entries

        #expect(actual == expected)
    }

    @Test func entriesSentAreRemovedAndThoseAddedSinceKept() {
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let now = Date(timeIntervalSince1970: 1_797_465_600)
        let entries = (0 ..< 3).map { index in
            RemoteLogEntry(
                date: now.addingTimeInterval(Double(index - 3)),
                level: .error,
                subsystem: "CloudSync",
                category: "DeviceSync",
                message: "Entry \(index)",
                context: context
            )
        }
        let expected = [entries[2]]

        let actual = LogOutbox().appending(entries, now: now).removing(sent: Array(entries.prefix(2))).entries

        #expect(actual == expected)
    }

    @Test func anOutboxEmptiedWhileItsEntriesWereSentStaysEmpty() {
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let now = Date(timeIntervalSince1970: 1_797_465_600)
        let sent = [
            RemoteLogEntry(date: now, level: .error, subsystem: "CloudSync", category: "DeviceSync", message: "Sent", context: context)
        ]
        let expected: [RemoteLogEntry] = []

        let actual = LogOutbox().removing(sent: sent).entries

        #expect(actual == expected)
    }

    @Test func anOutboxThatNoLongerBeginsWithTheEntriesSentIsLeftAsItIs() {
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let now = Date(timeIntervalSince1970: 1_797_465_600)
        let sent = RemoteLogEntry(
            date: now.addingTimeInterval(-2),
            level: .error,
            subsystem: "CloudSync",
            category: "DeviceSync",
            message: "Sent",
            context: context
        )
        let held = RemoteLogEntry(
            date: now.addingTimeInterval(-1),
            level: .error,
            subsystem: "CloudSync",
            category: "DeviceSync",
            message: "Held",
            context: context
        )
        let expected = [held]

        let actual = LogOutbox().appending([held], now: now).removing(sent: [sent]).entries

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message. Dates fall on
    // whole minutes over two and a half days, so some sit exactly a day before now; counts reach past
    // the capacity.
    @Test("Any appends keep what a naive reference keeps", .tags(.randomized))
    func anyAppendsMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
            let start = Date(timeIntervalSince1970: 1_797_465_600)
            var now = start
            var outbox = LogOutbox()
            var reference: [RemoteLogEntry] = []
            for append in 0 ..< generator.integer(in: 1 ... 6) {
                now = now.addingTimeInterval(Double(generator.integer(in: 0 ... 1_800)) * 60)
                let batch = (0 ..< generator.integer(in: 0 ... 700)).map { index in
                    RemoteLogEntry(
                        date: now.addingTimeInterval(-Double(generator.integer(in: 0 ... 3_600)) * 60),
                        level: .error,
                        subsystem: "CloudSync",
                        category: "DeviceSync",
                        message: "Entry \(append).\(index)",
                        context: context
                    )
                }

                outbox = outbox.appending(batch, now: now)
                reference += batch
                reference.removeAll { now.timeIntervalSince($0.time) > 86_400 }
                while reference.count > 1_000 {
                    reference.removeFirst()
                }

                #expect(outbox.entries == reference, "seed \(seed)")
            }
        }
    }
}
