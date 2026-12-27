import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Testing

// Changing what came before a kept entry, in the default store, kept in memory, so these tests write
// no files. The file store's failures are in MigraineLogTriggerFileStoreTests.swift.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogTriggerUpdateTests {
    @Test func anEntrysTriggersAreChangedAndReadBack() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let triggers = Triggers([.stress, .poorSleep])
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry.replacingTriggers(with: triggers)]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateTriggers(of: entry, to: triggers).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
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
                kind: .other(name: try PainName("Sinus pain"))
            )
            let triggers = Triggers([.alcohol], other: try TriggerName("Perfume"))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [
                MigraineEntry(id: entry.id, start: entry.start, end: entry.end, severity: .severe, kind: entry.kind, triggers: triggers)
            ]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateTriggers(of: entry, to: triggers).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // What else the entry holds comes from the log, so a caller holding a copy without its end
    // changes the triggers alone.
    @Test func onlyTheTriggersChangeWhateverElseTheEntryPassedHolds() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let kept = MigraineEntry(
                id: UUID(),
                start: Date(timeIntervalSince1970: 1_700_000_000),
                end: Date(timeIntervalSince1970: 1_700_003_600),
                severity: .mild,
                kind: .headache
            )
            let passed = MigraineEntry(id: kept.id, start: Date(timeIntervalSince1970: 1_700_000_100), kind: .backPain)
            let triggers = Triggers([.caffeine])
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [kept.replacingTriggers(with: triggers)]

            let sut = Container.migraineLogStore()
            try await sut.append(kept).execute()
            try await sut.updateTriggers(of: passed, to: triggers).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func triggersChangedAgainReplaceTheLastOnes() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry.replacingTriggers(with: Triggers([.period]))]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateTriggers(of: entry, to: Triggers([.stress, .alcohol])).execute()
            try await sut.updateTriggers(of: entry, to: Triggers([.period])).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func noTriggersClearTheOnesKept() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateTriggers(of: entry, to: Triggers(Set(Trigger.allCases), other: try TriggerName("Wind"))).execute()
            try await sut.updateTriggers(of: entry, to: Triggers()).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // Entries of one hour are filed together, so the one changed is told from the rest by its
    // identifier alone.
    @Test func changingOneOfSeveralEntriesInTheSameHourLeavesTheRest() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entries = [3_600, 4_000, 4_000, 7_199].map { MigraineEntry(start: Date(timeIntervalSince1970: Double($0))) }
            let triggers = Triggers([.strongSmell])
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = Set([entries[0], entries[1], entries[2].replacingTriggers(with: triggers), entries[3]])

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            try await sut.updateTriggers(of: entries[2], to: triggers).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(Set(actual) == expected)
            #expect(actual.count == expected.count)
        }
    }

    @Test func anEntryHeldTwiceHasBothCopiesChanged() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 5))
            let triggers = Triggers([.skippedMeal])
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry.replacingTriggers(with: triggers), entry.replacingTriggers(with: triggers)]

            let sut = Container.migraineLogStore()
            // The same sealed entry under a second name, as a log can hold it in two records.
            try await sut.append(entry).execute()
            let record = try #require(try await sut.unsyncedRecords(limit: 10).execute().first)
            let copy = MigraineLogRecord(name: "copy", hour: record.hour, keyIdentifier: record.keyIdentifier, sealed: record.sealed)
            try await sut.receive([copy]).execute()
            let kept = try await sut.entries(in: interval).execute()
            try await sut.updateTriggers(of: entry, to: triggers).execute()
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
                try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()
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
                try await sut.updateTriggers(of: unknown, to: Triggers([.stress])).execute()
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
                try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()
            } catch {
                actual = error as? MigraineLogError
            }

            #expect(actual == expected)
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
                try await sut.updateTriggers(of: passed, to: Triggers([.stress])).execute()
            } catch {
                actualError = error as? MigraineLogError
            }
            let actualEntries = try await sut.entries(in: interval).execute()

            #expect(actualError == expectedError)
            #expect(actualEntries == expectedEntries)
        }
    }

    // An eager update would change the entry as soon as the work was made.
    @Test func nothingChangesUntilTheWorkIsExecuted() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let triggers = Triggers([.brightLight])
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedBefore = [entry]
            let expectedAfter = [entry.replacingTriggers(with: triggers)]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let work = sut.updateTriggers(of: entry, to: triggers)
            let actualBefore = try await sut.entries(in: interval).execute()
            try await work.execute()
            let actualAfter = try await sut.entries(in: interval).execute()

            #expect(actualBefore == expectedBefore)
            #expect(actualAfter == expectedAfter)
        }
    }

    @Test func anUpdateCancelledBeforeItRunsThrowsCancellationErrorAndChangesNothing() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry]
            var actualError: (any Error)?

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let work = sut.updateTriggers(of: entry, to: Triggers([.stress]))
            work.cancel()
            do {
                try await work.execute()
            } catch {
                actualError = error
            }
            let actual = try await sut.entries(in: interval).execute()

            #expect(actualError is CancellationError)
            #expect(actual == expected)
        }
    }
}
