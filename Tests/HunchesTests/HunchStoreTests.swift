import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Hunches
import MigraineLog
import Mockable
import Testing

// The store in memory, as every screen resolves it until the app registers the file: its own key,
// real crypto, nothing reaching the Keychain.
@Suite(.timeLimit(.minutes(1)))
struct HunchStoreTests {
    @Test func aNewStoreHoldsNoHunches() async throws {
        let expected: [Hunch] = []
        var actual: [Hunch]?

        try await withTestContainer {
            Container.hunchStore.useProduction()
            let sut = Container.hunchStore()

            actual = try await sut.hunches().execute()
        }

        #expect(actual == expected)
    }

    @Test func hunchesKeptAreGivenBackInTheOrderKept() async throws {
        let first = try Hunch(conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4),
            HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11.1),
            HunchCondition(series: .relativeHumidity, measure: .sixHourChange, direction: .atOrAbove, threshold: 20)
        ])
        let second = try Hunch(kinds: .only(PainKind.other(name: PainName("Jaw pain")).category), conditions: [
            HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833.1)
        ])
        let expected = [first, second]
        var actual: [Hunch]?

        try await withTestContainer {
            Container.hunchStore.useProduction()
            let sut = Container.hunchStore()
            try await sut.keep(first).execute()
            try await sut.keep(second).execute()

            actual = try await sut.hunches().execute()
        }

        #expect(actual == expected)
    }

    @Test func keepingAHunchWithAKeptIdentifierChangesItInPlace() async throws {
        let id = UUID()
        let other = try Hunch(conditions: [HunchCondition(series: .usAirQualityIndex, measure: .level, direction: .atOrAbove, threshold: 101)])
        let original = try Hunch(id: id, conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002)
        ])
        let changed = try Hunch(id: id, kinds: .only(PainKind.headache.category), conditions: [
            HunchCondition(series: .weatherPressure, measure: .threeHourChange, direction: .atOrBelow, threshold: 3)
        ])
        let expected = [changed, other]
        var actual: [Hunch]?
        var actualRecords = 0

        try await withTestContainer {
            Container.hunchStore.useProduction()
            let sut = Container.hunchStore()
            try await sut.keep(original).execute()
            try await sut.keep(other).execute()

            try await sut.keep(changed).execute()

            actual = try await sut.hunches().execute()
            actualRecords = try await sut.unsyncedRecords(limit: 10).execute().count
        }

        #expect(actual == expected)
        #expect(actualRecords == 2)
    }

    @Test func aRemovedHunchIsntGivenBackAndLeavesItsTombstoneToSync() async throws {
        let removed = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002)])
        let kept = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expected = [kept]
        var actual: [Hunch]?
        var actualRecords = 0

        try await withTestContainer {
            Container.hunchStore.useProduction()
            let sut = Container.hunchStore()
            try await sut.keep(removed).execute()
            try await sut.keep(kept).execute()

            try await sut.remove(removed.id).execute()

            actual = try await sut.hunches().execute()
            actualRecords = try await sut.unsyncedRecords(limit: 10).execute().count
        }

        #expect(actual == expected)
        #expect(actualRecords == 2)
    }

    @Test func removingAHunchNotKeptThrowsHunchNotFound() async throws {
        let kept = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expected = HunchStoreError.hunchNotFound
        var actual: (any Error)?

        await withTestContainer {
            Container.hunchStore.useProduction()
            let sut = Container.hunchStore()
            do {
                try await sut.keep(kept).execute()

                try await sut.remove(UUID()).execute()
            } catch {
                actual = error
            }
        }

        #expect(actual as? HunchStoreError == expected)
    }

    @Test func removingAHunchTwiceThrowsHunchNotFound() async throws {
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expected = HunchStoreError.hunchNotFound
        var actual: (any Error)?

        await withTestContainer {
            Container.hunchStore.useProduction()
            let sut = Container.hunchStore()
            do {
                try await sut.keep(hunch).execute()
                try await sut.remove(hunch.id).execute()

                try await sut.remove(hunch.id).execute()
            } catch {
                actual = error
            }
        }

        #expect(actual as? HunchStoreError == expected)
    }

    @Test func keepingARemovedHunchAgainKeepsItAsNew() async throws {
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expected = [hunch]
        var actual: [Hunch]?

        try await withTestContainer {
            Container.hunchStore.useProduction()
            let sut = Container.hunchStore()
            try await sut.keep(hunch).execute()
            try await sut.remove(hunch.id).execute()

            try await sut.keep(hunch).execute()

            actual = try await sut.hunches().execute()
        }

        #expect(actual == expected)
    }

    @Test func everyResolutionInAContainerIsTheOneStore() async throws {
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expected = [hunch]
        var actual: [Hunch]?

        try await withTestContainer {
            Container.hunchStore.useProduction()
            try await Container.hunchStore().keep(hunch).execute()

            actual = try await Container.hunchStore().hunches().execute()
        }

        #expect(actual == expected)
    }

    @Test func theRevisionAdvancesAfterEachChangingCallAndNoOther() async throws {
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expected = [0, 0, 1, 1, 2, 3, 3, 4, 5]
        var actual: [Int] = []

        try await withTestContainer {
            Container.hunchStore.useProduction()
            let sut = Container.hunchStore()
            actual.append(sut.revision)
            _ = try await sut.hunches().execute()
            actual.append(sut.revision)
            try await sut.keep(hunch).execute()
            actual.append(sut.revision)
            let records = try await sut.unsyncedRecords(limit: 10).execute()
            try await sut.markSynced(records).execute()
            try await sut.markAllUnsynced().execute()
            actual.append(sut.revision)
            try await sut.remove(hunch.id).execute()
            actual.append(sut.revision)
            // A failed removal counts too: whoever read before it reads again.
            _ = try? await sut.remove(hunch.id).execute()
            actual.append(sut.revision)
            _ = try await sut.holdsRecordsUnderMissingKeys().execute()
            actual.append(sut.revision)
            try await sut.receive([]).execute()
            actual.append(sut.revision)
            try await sut.removeRecordsUnderMissingKeys().execute()
            actual.append(sut.revision)
        }

        #expect(actual == expected)
    }
}
