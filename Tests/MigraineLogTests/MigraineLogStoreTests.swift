import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Testing

// The default store, kept in memory, so these tests write no files.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogStoreTests {
    @Test func aLogWithNoEntriesGivesBackNone() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 1_000))
            let expected: [MigraineEntry] = []

            let sut = Container.migraineLogStore()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func oneAppendedEntryComesBack() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_600_000_000), end: Date(timeIntervalSince1970: 1_800_000_000))
            let expected = [entry]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func entriesAppendedOutOfOrderComeBackEarliestFirst() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entries = [30, 10, 20].map { MigraineEntry(start: Date(timeIntervalSince1970: Double($0))) }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 100))
            let expected = [entries[1], entries[2], entries[0]]

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEntryAppendedTwiceIsKeptTwice() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 5))
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 10))
            let expected = [entry, entry]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.append(entry).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func twoMigrainesLoggedAtTheSameMomentAreTwoEntries() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let moment = Date(timeIntervalSince1970: 5)
            let first = MigraineEntry(start: moment)
            let second = MigraineEntry(start: moment)
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 10))
            let expected: Set = [first.id, second.id]

            let sut = Container.migraineLogStore()
            try await sut.append(first).execute()
            try await sut.append(second).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(Set(actual.map(\.id)) == expected)
            #expect(actual.count == expected.count)
        }
    }

    @Test func aRangeGivesBackOnlyTheEntriesThatStartedInsideIt() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entries = [5, 9, 10, 15, 20, 21, 30].map { MigraineEntry(start: Date(timeIntervalSince1970: Double($0))) }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 10), end: Date(timeIntervalSince1970: 20))
            let expected: [Date] = [10, 15, 20].map { Date(timeIntervalSince1970: $0) }

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual.map(\.start) == expected)
        }
    }

    @Test func anEntryAtTheStartOfTheRangeIsInsideIt() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 10))
            let interval = DateInterval(start: Date(timeIntervalSince1970: 10), end: Date(timeIntervalSince1970: 20))
            let expected = [entry]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEntryAtTheEndOfTheRangeIsInsideIt() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 20))
            let interval = DateInterval(start: Date(timeIntervalSince1970: 10), end: Date(timeIntervalSince1970: 20))
            let expected = [entry]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func entriesJustOutsideTheRangeAreLeftOut() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let start = Date(timeIntervalSince1970: 10)
            let end = Date(timeIntervalSince1970: 20)
            let entries = [MigraineEntry(start: start.addingTimeInterval(-0.001)), MigraineEntry(start: end.addingTimeInterval(0.001))]
            let interval = DateInterval(start: start, end: end)
            let expected: [MigraineEntry] = []

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // The range is read by when each migraine started, so one that started before it and ended
    // inside it is left out.
    @Test func anEntryThatStartedBeforeTheRangeAndEndedInsideItIsLeftOut() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 5), end: Date(timeIntervalSince1970: 15), severity: nil)
            let interval = DateInterval(start: Date(timeIntervalSince1970: 10), end: Date(timeIntervalSince1970: 20))
            let expected: [MigraineEntry] = []

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEmptyRangeGivesBackOnlyTheEntriesThatStartedAtItsOneMoment() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let moment = Date(timeIntervalSince1970: 10)
            let entries = [
                MigraineEntry(start: Date(timeIntervalSince1970: 9)),
                MigraineEntry(start: moment),
                MigraineEntry(start: Date(timeIntervalSince1970: 11))
            ]
            let interval = DateInterval(start: moment, duration: 0)
            let expected = [entries[1]]

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEntryAtTheEndOfTimeComesBackFromARangeReachingIt() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entries = [MigraineEntry(start: Date(timeIntervalSince1970: .infinity)), MigraineEntry(start: Date(timeIntervalSince1970: 0))]
            let interval = DateInterval(start: .distantPast, end: Date(timeIntervalSince1970: .infinity))
            let expected = [entries[1], entries[0]]

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // A range can't run from the start of time to anywhere later: DateInterval's end is its start
    // plus its duration, and minus infinity plus infinity is NaN.
    @Test func anEntryAtTheStartOfTimeComesBackFromTheRangeAtThatMoment() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entries = [MigraineEntry(start: Date(timeIntervalSince1970: -.infinity)), MigraineEntry(start: Date(timeIntervalSince1970: 0))]
            let interval = DateInterval(start: Date(timeIntervalSince1970: -.infinity), duration: 0)
            let expected = [entries[0]]

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEntryWithNoValidStartIsKeptAndFallsInNoRange() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entries = [MigraineEntry(start: Date(timeIntervalSince1970: .nan)), MigraineEntry(start: Date(timeIntervalSince1970: 0))]
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entries[1]]

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test(arguments: [MigraineEntry.Severity.mild, .moderate, .severe])
    func anEntryKeepsItsIdentifierStartEndAndSeverity(_ severity: MigraineEntry.Severity) async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let expectedID = try #require(UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))
            let expectedStart = Date(timeIntervalSince1970: 1_712_345_678.123_456)
            let expectedEnd = Date(timeIntervalSince1970: 1_712_360_000.5)
            let entry = MigraineEntry(id: expectedID, start: expectedStart, end: expectedEnd, severity: severity)
            let interval = DateInterval(start: .distantPast, end: .distantFuture)

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let actual = try #require(try await sut.entries(in: interval).execute().first)

            #expect(actual.id == expectedID)
            #expect(actual.start == expectedStart)
            #expect(actual.end == expectedEnd)
            #expect(actual.severity == severity)
        }
    }

    @Test func anEntryWithNoEndOrSeverityComesBackWithNone() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedEnd: Date? = nil
            let expectedSeverity: MigraineEntry.Severity? = nil

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let actual = try #require(try await sut.entries(in: interval).execute().first)

            #expect(actual.end == expectedEnd)
            #expect(actual.severity == expectedSeverity)
        }
    }

    // An end at the reference date is stored as zero seconds, which the layout's zeros for "no end"
    // must not be mistaken for.
    @Test func anEndAtTheReferenceDateIsKeptAsAnEnd() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(
                id: UUID(),
                start: Date(timeIntervalSinceReferenceDate: -1),
                end: Date(timeIntervalSinceReferenceDate: 0),
                severity: nil
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // An eager append would keep the entry once on its own and again when executed. The extra read
    // after execute() goes through the same model actor, so an eager run that started first has
    // finished before the final read.
    @Test func nothingRunsUntilTheWorkIsExecuted() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedBefore: [MigraineEntry] = []
            let expectedAfter = [entry]

            let sut = Container.migraineLogStore()
            let work = sut.append(entry)
            let actualBefore = try await sut.entries(in: interval).execute()
            try await work.execute()
            _ = try await sut.entries(in: interval).execute()
            let actualAfter = try await sut.entries(in: interval).execute()

            #expect(actualBefore == expectedBefore)
            #expect(actualAfter == expectedAfter)
        }
    }

    @Test func anAppendCancelledBeforeItRunsThrowsCancellationErrorAndKeepsNothing() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [MigraineEntry] = []

            var actualError: (any Error)?

            let sut = Container.migraineLogStore()
            let work = sut.append(entry)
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

    @Test func everyResolutionInAContainerSharesOneLog() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry]

            try await Container.migraineLogStore().append(entry).execute()
            let sut = Container.migraineLogStore()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func theDefaultLogKeepsItsEntriesInMemoryAlone() async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected: [MigraineEntry] = []
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            try await Container.migraineLogStore().append(entry).execute()
        }

        let actual = try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let sut = Container.migraineLogStore()
            return try await sut.entries(in: interval).execute()
        }

        #expect(actual == expected)
    }
}
