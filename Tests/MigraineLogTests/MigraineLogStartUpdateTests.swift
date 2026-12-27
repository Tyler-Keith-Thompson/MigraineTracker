import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import Mockable
import PropertyBased
import Sampling
import Testing

// Changing when a kept entry started, in the default store, kept in memory, but for the sync merge,
// which reads back two file stores as two devices (MigraineLogSyncMergeTests.swift has the shape).
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogStartUpdateTests {
    // 3:00 PM to 1:20 PM on November 14, 2023: another hour, which the entry is filed in after.
    @Test func anEntrysStartIsChangedAndReadBackInItsNewHourAlone() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_699_974_000))
            let moved = Date(timeIntervalSince1970: 1_699_968_000)
            let newHour = DateInterval(start: Date(timeIntervalSince1970: 1_699_966_800), duration: 3_599)
            let oldHour = DateInterval(start: Date(timeIntervalSince1970: 1_699_974_000), duration: 3_599)
            let expectedNewHour = [entry.replacingStart(with: moved)]
            let expectedOldHour: [MigraineEntry] = []

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateStart(of: entry, to: moved).execute()
            let actualNewHour = try await sut.entries(in: newHour).execute()
            let actualOldHour = try await sut.entries(in: oldHour).execute()

            #expect(actualNewHour == expectedNewHour)
            #expect(actualOldHour == expectedOldHour)
        }
    }

    @Test func everythingElseTheEntryHoldsIsKept() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(
                id: UUID(),
                start: Date(timeIntervalSince1970: 1_700_000_000.25),
                end: Date(timeIntervalSince1970: 1_700_003_600),
                severity: .severe,
                kind: .headache,
                triggers: Triggers([.stress])
            )
            let moved = Date(timeIntervalSince1970: 1_699_999_000)
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [
                MigraineEntry(id: entry.id, start: moved, end: entry.end, severity: .severe, kind: .headache, triggers: Triggers([.stress]))
            ]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateStart(of: entry, to: moved).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEntryHeldTwiceHasBothCopiesMoved() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 3_700))
            let start = Date(timeIntervalSince1970: 9_000)
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry.replacingStart(with: start), entry.replacingStart(with: start)]

            let sut = Container.migraineLogStore()
            // The same sealed entry under a second name, as a log can hold it in two records.
            try await sut.append(entry).execute()
            let record = try #require(try await sut.unsyncedRecords(limit: 10).execute().first)
            let copy = MigraineLogRecord(name: "copy", hour: record.hour, keyIdentifier: record.keyIdentifier, sealed: record.sealed)
            try await sut.receive([copy]).execute()
            let kept = try await sut.entries(in: interval).execute()
            try await sut.updateStart(of: entry, to: start).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(kept == [entry, entry])
            #expect(actual == expected)
        }
    }

    // Moved, then found by its new start: the second change looks in the new hour.
    @Test func anEntryMovedTwiceIsFoundByTheStartItWasMovedTo() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 36_000))
            let first = entry.replacingStart(with: Date(timeIntervalSince1970: 7_200))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry.replacingStart(with: Date(timeIntervalSince1970: 100))]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateStart(of: entry, to: first.start).execute()
            try await sut.updateStart(of: first, to: Date(timeIntervalSince1970: 100)).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func changingOneOfSeveralEntriesInTheSameHourLeavesTheRest() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let moving = MigraineEntry(start: Date(timeIntervalSince1970: 3_700))
            let staying = MigraineEntry(start: Date(timeIntervalSince1970: 3_800))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [moving.replacingStart(with: Date(timeIntervalSince1970: 10)), staying]

            let sut = Container.migraineLogStore()
            try await sut.append(moving).execute()
            try await sut.append(staying).execute()
            try await sut.updateStart(of: moving, to: Date(timeIntervalSince1970: 10)).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func changingAnEntryInAnEmptyLogThrowsEntryNotFound() async {
        await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let expected = MigraineLogError.entryNotFound
            var actual: MigraineLogError?

            let sut = Container.migraineLogStore()
            do {
                try await sut.updateStart(of: entry, to: Date(timeIntervalSince1970: 2)).execute()
            } catch {
                actual = error as? MigraineLogError
            }

            #expect(actual == expected)
        }
    }

    @Test func anEntryNeverKeptThrowsEntryNotFoundAndChangesNothing() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let kept = MigraineEntry(start: Date(timeIntervalSince1970: 10))
            let unknown = MigraineEntry(start: Date(timeIntervalSince1970: 10))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedError = MigraineLogError.entryNotFound
            let expectedEntries = [kept]
            var actualError: MigraineLogError?

            let sut = Container.migraineLogStore()
            try await sut.append(kept).execute()
            do {
                try await sut.updateStart(of: unknown, to: Date(timeIntervalSince1970: 7_200)).execute()
            } catch {
                actualError = error as? MigraineLogError
            }
            let actualEntries = try await sut.entries(in: interval).execute()

            #expect(actualError == expectedError)
            #expect(actualEntries == expectedEntries)
        }
    }

    @Test func anEntryPassedWithAStartInAnotherHourThrowsEntryNotFound() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let kept = MigraineEntry(start: Date(timeIntervalSince1970: 3_600))
            let passed = MigraineEntry(id: kept.id, start: Date(timeIntervalSince1970: 3_599))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedError = MigraineLogError.entryNotFound
            let expectedEntries = [kept]
            var actualError: MigraineLogError?

            let sut = Container.migraineLogStore()
            try await sut.append(kept).execute()
            do {
                try await sut.updateStart(of: passed, to: Date(timeIntervalSince1970: 10)).execute()
            } catch {
                actualError = error as? MigraineLogError
            }
            let actualEntries = try await sut.entries(in: interval).execute()

            #expect(actualError == expectedError)
            #expect(actualEntries == expectedEntries)
        }
    }

    @Test func anEntryRemovedThrowsEntryNotFound() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let expected = MigraineLogError.entryNotFound
            var actual: MigraineLogError?

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.remove(entry).execute()
            do {
                try await sut.updateStart(of: entry, to: Date(timeIntervalSince1970: 2)).execute()
            } catch {
                actual = error as? MigraineLogError
            }

            #expect(actual == expected)
        }
    }

    @Test func changingAnEntrysStartChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let before = sut.revision
            try await sut.updateStart(of: entry, to: Date(timeIntervalSince1970: 1_699_990_000)).execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func aChangeOfStartThatFailsStillChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let unknown = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))

            let sut = Container.migraineLogStore()
            try await sut.append(kept).execute()
            let before = sut.revision
            _ = try? await sut.updateStart(of: unknown, to: Date(timeIntervalSince1970: 1)).execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    // The record goes out as a change, not synced until sent, and the other device files it in the
    // new hour; a later change of the start there wins over an earlier one here, and this device
    // takes it.
    @Test func aChangeOfStartReachesTheOtherDeviceAndTheLaterChangeWins() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 36_000))
        let earlier = entry.replacingStart(with: Date(timeIntervalSince1970: 18_000))
        let later = entry.replacingStart(with: Date(timeIntervalSince1970: 7_200))
        let padHour = DateInterval(start: Date(timeIntervalSince1970: 18_000), duration: 3_599)
        let phoneHour = DateInterval(start: Date(timeIntervalSince1970: 7_200), duration: 3_599)
        let expectedOnPad = [earlier]
        let expectedOnPhone = [later]
        var actualOnPad: [MigraineEntry] = []
        var actualOnPhone: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            func store(_ url: URL, _ body: (any MigraineLogStore) async throws -> Void) async throws {
                try await withTestContainer {
                    Container.migraineLogFileStore.useProduction()
                    Container.dataKeyStore.register { dataKeys }
                    try await body(Container.migraineLogFileStore(url))
                }
            }
            var added: [MigraineLogRecord] = []
            try await store(phone) { sut in
                try await sut.append(entry).execute()
                added = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced(added).execute()
            }
            var moved: [MigraineLogRecord] = []
            try await store(phone) { sut in
                try await sut.updateStart(of: entry, to: earlier.start).execute()
                moved = try await sut.unsyncedRecords(limit: 10).execute()
            }
            var movedAgain: [MigraineLogRecord] = []
            try await store(pad) { sut in
                try await sut.receive(added).execute()
                try await sut.receive(moved).execute()
                actualOnPad = try await sut.entries(in: padHour).execute()
                try await sut.updateStart(of: earlier, to: later.start).execute()
                movedAgain = try await sut.unsyncedRecords(limit: 10).execute()
            }
            try await store(phone) { sut in
                try await sut.receive(movedAgain).execute()
                actualOnPhone = try await sut.entries(in: phoneHour).execute()
            }
        }

        #expect(actualOnPad == expectedOnPad)
        #expect(actualOnPhone == expectedOnPhone)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message.
    @Test("Moving any of several entries keeps what an array would", .tags(.randomized))
    func movingAnyOfSeveralEntriesKeepsWhatAnArrayWould() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 50, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let entries = (0 ..< generator.integer(in: 1 ... 6)).map { _ in
                MigraineEntry(start: Date(timeIntervalSince1970: Double(generator.integer(in: 0 ... 100_000))))
            }
            let index = generator.integer(in: 0 ... entries.count - 1)
            let start = Date(timeIntervalSince1970: Double(generator.integer(in: 0 ... 100_000)))
            var reference = entries
            reference[index] = entries[index].replacingStart(with: start)
            let expected = Set(reference)

            await withTestContainer {
                Container.migraineLogStore.useProduction()

                let sut = Container.migraineLogStore()
                var actual: Set<MigraineEntry> = []
                do {
                    for entry in entries {
                        try await sut.append(entry).execute()
                    }
                    try await sut.updateStart(of: entries[index], to: start).execute()
                    actual = Set(try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute())
                } catch {
                    Issue.record("seed \(seed): \(error)")
                }

                #expect(actual == expected, "seed \(seed)")
            }
        }
    }
}
