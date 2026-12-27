import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Testing

// Removing an entry from the default store, kept in memory, so these tests write no files. The
// file store's failures are in MigraineLogRemoveFileStoreTests.swift.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogRemoveTests {
    @Test func aRemovedEntryNoLongerComesBack() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [MigraineEntry] = []

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.remove(entry).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func removingOneEntryKeepsTheOthers() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entries = [10, 7_200, 90_000].map { MigraineEntry(start: Date(timeIntervalSince1970: Double($0))) }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entries[0], entries[2]]

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            try await sut.remove(entries[1]).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // Entries of one hour are filed together, so the one removed is told from the rest by its
    // identifier alone.
    @Test func removingOneOfSeveralEntriesInTheSameHourKeepsTheRest() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entries = [3_600, 4_000, 4_000, 7_199].map { MigraineEntry(start: Date(timeIntervalSince1970: Double($0))) }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: Set = [entries[0].id, entries[1].id, entries[3].id]

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            try await sut.remove(entries[2]).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(Set(actual.map(\.id)) == expected)
            #expect(actual.count == expected.count)
        }
    }

    @Test func removingFromAnEmptyLogThrowsEntryNotFound() async {
        await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let expected = MigraineLogError.entryNotFound
            var actual: MigraineLogError?

            let sut = Container.migraineLogStore()
            do {
                try await sut.remove(entry).execute()
            } catch {
                actual = error as? MigraineLogError
            }

            #expect(actual == expected)
        }
    }

    @Test func removingAnEntryTwiceThrowsEntryNotFoundTheSecondTime() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let other = MigraineEntry(start: Date(timeIntervalSince1970: 2))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedError = MigraineLogError.entryNotFound
            let expectedEntries = [other]
            var actualError: MigraineLogError?

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.append(other).execute()
            try await sut.remove(entry).execute()
            do {
                try await sut.remove(entry).execute()
            } catch {
                actualError = error as? MigraineLogError
            }
            let actualEntries = try await sut.entries(in: interval).execute()

            #expect(actualError == expectedError)
            #expect(actualEntries == expectedEntries)
        }
    }

    @Test func anEntryNeverKeptThrowsEntryNotFoundAndRemovesNothing() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let neverKept = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedError = MigraineLogError.entryNotFound
            let expectedEntries = [kept]
            var actualError: MigraineLogError?

            let sut = Container.migraineLogStore()
            try await sut.append(kept).execute()
            do {
                try await sut.remove(neverKept).execute()
            } catch {
                actualError = error as? MigraineLogError
            }
            let actualEntries = try await sut.entries(in: interval).execute()

            #expect(actualError == expectedError)
            #expect(actualEntries == expectedEntries)
        }
    }

    // The entry is looked for in the hour its start falls in, so a copy whose start was moved to
    // another hour isn't found there.
    @Test func anEntryPassedWithAStartInAnotherHourThrowsEntryNotFound() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let moved = MigraineEntry(id: entry.id, start: Date(timeIntervalSince1970: 3_600))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedError = MigraineLogError.entryNotFound
            let expectedEntries = [entry]
            var actualError: MigraineLogError?

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            do {
                try await sut.remove(moved).execute()
            } catch {
                actualError = error as? MigraineLogError
            }
            let actualEntries = try await sut.entries(in: interval).execute()

            #expect(actualError == expectedError)
            #expect(actualEntries == expectedEntries)
        }
    }

    // Found by its identifier in its hour: a copy with another start in that hour, or an end and a
    // severity, is the same entry.
    @Test func anEntryIsFoundByItsIdentifierAmongThoseOfItsHour() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 3_600))
            let copy = MigraineEntry(
                id: entry.id,
                start: Date(timeIntervalSince1970: 7_199),
                end: Date(timeIntervalSince1970: 9_000),
                severity: .severe
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [MigraineEntry] = []

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.remove(copy).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEntryHeldTwiceIsRemovedOnceAndForAll() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 5))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [MigraineEntry] = []

            let sut = Container.migraineLogStore()
            // The same sealed entry under a second name, as a log can hold it in two records.
            try await sut.append(entry).execute()
            let record = try #require(try await sut.unsyncedRecords(limit: 10).execute().first)
            let copy = MigraineLogRecord(name: "copy", hour: record.hour, keyIdentifier: record.keyIdentifier, sealed: record.sealed)
            try await sut.receive([copy]).execute()
            let kept = try await sut.entries(in: interval).execute()
            try await sut.remove(entry).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(kept == [entry, entry])
            #expect(actual == expected)
        }
    }

    // No range reads back an entry with no valid start, and none reaches both ends of time, so
    // each is shown gone by a second removal that finds nothing.
    @Test(arguments: [Double.infinity, -.infinity, .nan])
    func anEntryAtTheEdgeOfTimeOrWithNoValidStartIsRemoved(_ start: Double) async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: start))
            let other = MigraineEntry(start: Date(timeIntervalSince1970: 0))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedError = MigraineLogError.entryNotFound
            let expectedEntries = [other]
            var actualError: MigraineLogError?

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.append(other).execute()
            try await sut.remove(entry).execute()
            do {
                try await sut.remove(entry).execute()
            } catch {
                actualError = error as? MigraineLogError
            }
            let actualEntries = try await sut.entries(in: interval).execute()

            #expect(actualError == expectedError)
            #expect(actualEntries == expectedEntries)
        }
    }

    // An eager removal would remove the entry as soon as the work was made.
    @Test func nothingIsRemovedUntilTheWorkIsExecuted() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedBefore = [entry]
            let expectedAfter: [MigraineEntry] = []

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let work = sut.remove(entry)
            let actualBefore = try await sut.entries(in: interval).execute()
            try await work.execute()
            let actualAfter = try await sut.entries(in: interval).execute()

            #expect(actualBefore == expectedBefore)
            #expect(actualAfter == expectedAfter)
        }
    }

    @Test func aRemovalCancelledBeforeItRunsThrowsCancellationErrorAndRemovesNothing() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry]
            var actualError: (any Error)?

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let work = sut.remove(entry)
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
