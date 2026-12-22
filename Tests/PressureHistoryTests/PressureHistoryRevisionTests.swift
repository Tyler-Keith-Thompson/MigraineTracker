// The revision a reader keeps beside what it read: every call that can change what a read returns
// changes it once it finishes, a compaction only when it changed something, and no read, sync mark
// or refused forecast does. The default store, kept in memory, so these tests write no files.

import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Testing

@Suite("PressureHistory: revision", .timeLimit(.minutes(1)))
struct PressureHistoryRevisionTests {
    @Test func appendingReadingsChangesTheRevision() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 1_700_000_000), source: .weather
            )

            let sut = Container.pressureHistoryStore()
            let before = sut.revision
            try await sut.append([reading]).execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func aForecastRefusedBeforeTheStoreOpensLeavesTheRevisionAsItWas() async throws {
        await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let forecast = PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 1_700_000_000), source: .forecast
            )

            let sut = Container.pressureHistoryStore()
            let expected = sut.revision
            await #expect(throws: PressureHistoryError.forecastNotKept) {
                try await sut.append([forecast]).execute()
            }
            let actual = sut.revision

            #expect(actual == expected)
        }
    }

    @Test func aCompactionThatThinsReadingsChangesTheRevision() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let moment = Date(timeIntervalSince1970: 1_700_000_000)
            let readings = [1_013.0, 1_012.0].map {
                PressureReading(pressure: Measurement(value: $0, unit: .hectopascals), timestamp: moment, source: .barometer)
            }

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let before = sut.revision
            let compaction = try await sut.compact(now: moment).execute()
            let actual = sut.revision

            #expect(compaction != .unchanged)
            #expect(actual != before)
        }
    }

    @Test func aCompactionThatChangesNothingLeavesTheRevisionAsItWas() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let moment = Date(timeIntervalSince1970: 1_700_000_000)
            let reading = PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: moment, source: .barometer)

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let expected = sut.revision
            let compaction = try await sut.compact(now: moment).execute()
            let actual = sut.revision

            #expect(compaction == .unchanged)
            #expect(actual == expected)
        }
    }

    @Test func removingEveryReadingChangesTheRevision() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 1_700_000_000), source: .weather
            )

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let before = sut.revision
            try await sut.removeAll().execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func receivingRecordsChangesTheRevision() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 1_700_000_000), source: .weather
            )

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let records = try await sut.unsyncedRecords(limit: 10).execute()
            let before = sut.revision
            try await sut.receive(records).execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func removingRecordsUnderMissingKeysChangesTheRevision() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()

            let sut = Container.pressureHistoryStore()
            let before = sut.revision
            try await sut.removeRecordsUnderMissingKeys().execute()
            let actual = sut.revision

            #expect(actual != before)
        }
    }

    @Test func readingAndMarkingRecordsSyncedLeaveTheRevisionAsItWas() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 1_700_000_000), source: .weather
            )
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 1_800_000_000))

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let expected = sut.revision
            _ = try await sut.entries(in: interval).execute()
            _ = try await sut.readings(in: interval).execute()
            let records = try await sut.unsyncedRecords(limit: 10).execute()
            try await sut.markSynced(records).execute()
            try await sut.markAllUnsynced().execute()
            _ = try await sut.holdsRecordsUnderMissingKeys().execute()
            let actual = sut.revision

            #expect(actual == expected)
        }
    }

    // Against a reference that counts the changing calls: appends always change it, compactions
    // only when the reference says one changes something, reads never.
    @Test("The revision counts the changing calls and nothing else", .tags(.randomized))
    func theRevisionCountsTheChangingCallsAndNothingElse() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 50, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let calls = (0 ..< generator.integer(in: 0 ... 12)).map { _ in generator.integer(in: 0 ... 2) }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 100_000))
            let moment = Date(timeIntervalSince1970: 60)

            await withTestContainer {
                Container.pressureHistoryStore.useProduction()

                let sut = Container.pressureHistoryStore()
                let first = sut.revision
                var expected = 0
                // The reference: how many readings of the one minute are kept, which a compaction
                // thins to one.
                var kept = 0
                for call in calls {
                    switch call {
                    case 0:
                        let reading = PressureReading(
                            pressure: Measurement(value: 1_000 + Double(kept), unit: .hectopascals), timestamp: moment, source: .barometer
                        )
                        try? await sut.append([reading]).execute()
                        kept += 1
                        expected += 1
                    case 1:
                        _ = try? await sut.compact(now: moment).execute()
                        expected += kept > 1 ? 1 : 0
                        kept = min(kept, 1)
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
