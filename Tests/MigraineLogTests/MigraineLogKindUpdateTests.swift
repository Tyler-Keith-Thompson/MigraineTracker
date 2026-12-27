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

// Changing what kind of pain a kept entry was, in the default store, kept in memory, but for the
// reopened store and the sync, which read back file stores (MigraineLogSyncMergeTests.swift has the
// shape).
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogKindUpdateTests {
    @Test func anEntrysKindIsChangedAndEverythingElseItHoldsIsKept() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(
                id: UUID(),
                start: Date(timeIntervalSince1970: 1_700_000_000.25),
                end: Date(timeIntervalSince1970: 1_700_003_600),
                severity: .severe,
                kind: .migraine,
                triggers: Triggers([.stress], other: try TriggerName("Long drive"))
            )
            let kind = PainKind.jointPain(.knees)
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [
                MigraineEntry(
                    id: entry.id,
                    start: entry.start,
                    end: entry.end,
                    severity: .severe,
                    kind: kind,
                    triggers: Triggers([.stress], other: try TriggerName("Long drive"))
                )
            ]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateKind(of: entry, to: kind).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aNamedKindIsKeptWithItsName() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 3_600), kind: .headache)
            let kind = PainKind.other(name: try PainName("Sinus pain"))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry.replacingKind(with: kind)]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateKind(of: entry, to: kind).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // Changed, then found again: the kind passed with the entry doesn't matter, only its identifier and start.
    @Test func anEntryChangedTwiceTakesTheLastKind() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 36_000))
            let first = entry.replacingKind(with: .backPain)
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry.replacingKind(with: .headache)]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateKind(of: entry, to: .backPain).execute()
            try await sut.updateKind(of: first, to: .headache).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func changingOneOfSeveralEntriesInTheSameHourLeavesTheRest() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let changing = MigraineEntry(start: Date(timeIntervalSince1970: 3_700))
            let staying = MigraineEntry(start: Date(timeIntervalSince1970: 3_800))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [changing.replacingKind(with: .backPain), staying]

            let sut = Container.migraineLogStore()
            try await sut.append(changing).execute()
            try await sut.append(staying).execute()
            try await sut.updateKind(of: changing, to: .backPain).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEntryHeldTwiceHasBothCopiesChanged() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 3_700))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry.replacingKind(with: .headache), entry.replacingKind(with: .headache)]

            let sut = Container.migraineLogStore()
            // The same sealed entry under a second name, as a log can hold it in two records.
            try await sut.append(entry).execute()
            let record = try #require(try await sut.unsyncedRecords(limit: 10).execute().first)
            let copy = MigraineLogRecord(name: "copy", hour: record.hour, keyIdentifier: record.keyIdentifier, sealed: record.sealed)
            try await sut.receive([copy]).execute()
            let kept = try await sut.entries(in: interval).execute()
            try await sut.updateKind(of: entry, to: .headache).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(kept == [entry, entry])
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
                try await sut.updateKind(of: entry, to: .headache).execute()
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
                try await sut.updateKind(of: unknown, to: .headache).execute()
            } catch {
                actualError = error as? MigraineLogError
            }
            let actualEntries = try await sut.entries(in: interval).execute()

            #expect(actualError == expectedError)
            #expect(actualEntries == expectedEntries)
        }
    }

    // The last second of the hour before: the entry is looked for in that hour, and isn't there.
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
                try await sut.updateKind(of: passed, to: .headache).execute()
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
                try await sut.updateKind(of: entry, to: .headache).execute()
            } catch {
                actual = error as? MigraineLogError
            }

            #expect(actual == expected)
        }
    }

    @Test func changingAnEntrysKindChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let before = sut.revision
            try await sut.updateKind(of: entry, to: .headache).execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func aChangeOfKindThatFailsStillChangesTheRevision() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let unknown = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))

            let sut = Container.migraineLogStore()
            try await sut.append(kept).execute()
            let before = sut.revision
            _ = try? await sut.updateKind(of: unknown, to: .headache).execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func aChangedKindIsKeptWhenTheStoreIsReopened() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1), end: nil, severity: nil, triggers: Triggers([.caffeine]))
        let kind = PainKind.jointPain(nil)
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [entry.replacingKind(with: kind)]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                try await sut.updateKind(of: entry, to: kind).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.migraineLogFileStore(url).entries(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The change goes out as the same record, under its own name, not synced until sent; the other
    // device takes it in place of the entry it held, so it holds one entry of the new kind, not two.
    // A later change there wins over the earlier one here, and this device takes it.
    @Test func aChangeOfKindReachesTheOtherDeviceAsTheSameEntryAndTheLaterChangeWins() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 36_000))
        let earlier = entry.replacingKind(with: .headache)
        let later = entry.replacingKind(with: .backPain)
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedOnPad = [earlier]
        let expectedOnPhone = [later]
        var actualNames: [String] = []
        var actualOnPad: [MigraineEntry] = []
        var actualOnPhone: [MigraineEntry] = []
        var addedNames: [String] = []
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
            addedNames = added.map(\.name)
            var changed: [MigraineLogRecord] = []
            try await store(phone) { sut in
                try await sut.updateKind(of: entry, to: .headache).execute()
                changed = try await sut.unsyncedRecords(limit: 10).execute()
            }
            actualNames = changed.map(\.name)
            var changedAgain: [MigraineLogRecord] = []
            try await store(pad) { sut in
                try await sut.receive(added).execute()
                try await sut.receive(changed).execute()
                actualOnPad = try await sut.entries(in: interval).execute()
                try await sut.updateKind(of: earlier, to: .backPain).execute()
                changedAgain = try await sut.unsyncedRecords(limit: 10).execute()
            }
            try await store(phone) { sut in
                try await sut.receive(changedAgain).execute()
                actualOnPhone = try await sut.entries(in: interval).execute()
            }
        }

        #expect(actualNames == addedNames)
        #expect(actualOnPad == expectedOnPad)
        #expect(actualOnPhone == expectedOnPhone)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message.
    // An eager update would change the entry as soon as the work was made.
    @Test func nothingChangesUntilTheWorkIsExecuted() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let kind = PainKind.headache
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedBefore = [entry]
            let expectedAfter = [entry.replacingKind(with: kind)]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let work = sut.updateKind(of: entry, to: kind)
            let actualBefore = try await sut.entries(in: interval).execute()
            try await work.execute()
            let actualAfter = try await sut.entries(in: interval).execute()

            #expect(actualBefore == expectedBefore)
            #expect(actualAfter == expectedAfter)
        }
    }

    @Test("Changing the kind of any of several entries keeps what an array would", .tags(.randomized))
    func changingTheKindOfAnyOfSeveralEntriesKeepsWhatAnArrayWould() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let kinds: [PainKind] = [.migraine, .headache, .backPain, .jointPain(nil), .jointPain(.knees)]
        await propertyCheck(count: 50, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let entries = (0 ..< generator.integer(in: 1 ... 6)).map { _ in
                MigraineEntry(start: Date(timeIntervalSince1970: Double(generator.integer(in: 0 ... 100_000))))
            }
            let index = generator.integer(in: 0 ... entries.count - 1)
            let kind = kinds[generator.integer(in: 0 ... kinds.count - 1)]
            var reference = entries
            reference[index] = entries[index].replacingKind(with: kind)
            let expected = Set(reference)

            await withTestContainer {
                Container.migraineLogStore.useProduction()

                let sut = Container.migraineLogStore()
                var actual: Set<MigraineEntry> = []
                do {
                    for entry in entries {
                        try await sut.append(entry).execute()
                    }
                    try await sut.updateKind(of: entries[index], to: kind).execute()
                    actual = Set(try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute())
                } catch {
                    Issue.record("seed \(seed): \(error)")
                }

                #expect(actual == expected, "seed \(seed)")
            }
        }
    }
}
