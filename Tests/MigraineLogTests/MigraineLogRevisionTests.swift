// The revision a reader keeps beside what it read: every call that can change what a read returns
// changes it once it finishes, whether it succeeded or not, and no read or sync mark does. The
// default store, kept in memory, so these tests write no files.

import Afluent
import DependencyInjection
import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Testing

@Suite("MigraineLog: revision", .timeLimit(.minutes(1)))
struct MigraineLogRevisionTests {
    @Test func appendingAnEntryChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))

            let sut = Container.migraineLogStore()
            let before = sut.revision
            try await sut.append(entry).execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func removingAnEntryChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let before = sut.revision
            try await sut.remove(entry).execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func changingAnEntrysTriggersChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let triggers = Triggers([.stress])

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let before = sut.revision
            try await sut.updateTriggers(of: entry, to: triggers).execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func removingEveryEntryChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let before = sut.revision
            try await sut.removeAll().execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func receivingRecordsChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let records = try await sut.unsyncedRecords(limit: 10).execute()
            let before = sut.revision
            try await sut.receive(records).execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func removingRecordsUnderMissingKeysChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()

            let sut = Container.migraineLogStore()
            let before = sut.revision
            try await sut.removeRecordsUnderMissingKeys().execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func aRemovalThatFailsStillChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let held = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let missing = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))

            let sut = Container.migraineLogStore()
            try await sut.append(held).execute()
            let before = sut.revision
            await #expect(throws: MigraineLogError.entryNotFound) {
                try await sut.remove(missing).execute()
            }
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func readingAndMarkingRecordsSyncedLeaveTheRevisionAsItWas() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 1_800_000_000))

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let expected = sut.revision
            _ = try await sut.entries(in: interval).execute()
            let records = try await sut.unsyncedRecords(limit: 10).execute()
            try await sut.markSynced(records).execute()
            try await sut.markAllUnsynced().execute()
            _ = try await sut.holdsRecordsUnderMissingKeys().execute()
            let actual = sut.revision

            #expect(actual == expected)
        }
    }

    // Against a reference that counts the changing calls: the revision is the store's own count, so
    // it moves exactly as often as a changing call finishes, and a read never moves it.
    @Test("The revision counts the changing calls and nothing else", .tags(.randomized))
    func theRevisionCountsTheChangingCallsAndNothingElse() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 50, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let calls = (0 ..< generator.integer(in: 0 ... 12)).map { _ in generator.integer(in: 0 ... 3) }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 100_000))
            let expected = calls.filter { $0 != 3 }.count

            await withTestContainer {
                Container.migraineLogStore.useProduction()

                let sut = Container.migraineLogStore()
                let first = sut.revision
                var held: [MigraineEntry] = []
                for (index, call) in calls.enumerated() {
                    switch call {
                    case 0:
                        let entry = MigraineEntry(start: Date(timeIntervalSince1970: Double(index) * 600))
                        try? await sut.append(entry).execute()
                        held.append(entry)
                    case 1:
                        try? await sut.remove(held.popLast() ?? MigraineEntry(start: Date(timeIntervalSince1970: 50))).execute()
                    case 2:
                        let entry = held.last ?? MigraineEntry(start: Date(timeIntervalSince1970: 50))
                        try? await sut.updateTriggers(of: entry, to: Triggers([.caffeine])).execute()
                    default:
                        _ = try? await sut.entries(in: interval).execute()
                    }
                }
                let actual = sut.revision - first

                #expect(actual == expected, "seed \(seed)")
            }
        }
    }
}
