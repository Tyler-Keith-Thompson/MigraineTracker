// Property tests against a naive reference: whatever entries are appended, each is sealed and opened
// back unchanged, and a range gives back exactly the reference's filter of them by
// `DateInterval.contains` on their start, earliest first. Each test is self-contained; see
// MigraineLogStoreTests.swift.

import Afluent
import DependencyInjection
import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

@Suite("MigraineLog: properties", .timeLimit(.minutes(1)))
struct MigraineLogPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)` (not `.fixedSeed`, which replays swift-property-based's own
    // generator and changes between its releases). Draws are append-only: a new field draws last.
    // Every field is drawn, the identifier byte by byte, and the times over a few hours with some on
    // whole hours, so entries land on the edges of the hours they are filed by.
    @Test("Every entry is sealed and opened back unchanged", .tags(.randomized))
    func everyEntryIsSealedAndOpenedBackUnchanged() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let hour = 3_600.0
            let severities: [MigraineEntry.Severity?] = [nil, .mild, .moderate, .severe]
            let entries = (0 ..< generator.integer(in: 0 ... 10)).map { _ in
                let bytes = (0 ..< 16).map { _ in UInt8(generator.integer(in: 0 ... 255)) }
                let start = generator.bernoulli(0.25)
                    ? Double(generator.integer(in: -2 ... 4)) * hour
                    : generator.uniform(in: -2 * hour ..< 4 * hour)
                let end: Date? = generator.bernoulli(0.5) ? Date(timeIntervalSince1970: start + generator.uniform(in: 0 ..< 3 * hour)) : nil
                return MigraineEntry(
                    id: UUID(uuid: (
                        bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                        bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
                    )),
                    start: Date(timeIntervalSince1970: start),
                    end: end,
                    severity: severities[generator.integer(in: 0 ... 3)]
                )
            }
            let expected = Set(entries)

            await withTestContainer {
                Container.migraineLogStore.useProduction()

                let sut = Container.migraineLogStore()
                var actual: [MigraineEntry] = []
                do {
                    for entry in entries {
                        try await sut.append(entry).execute()
                    }
                    actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    Issue.record(error, "seed \(seed)")
                }

                #expect(Set(actual) == expected, "seed \(seed)")
                #expect(actual.count == entries.count, "seed \(seed)")
            }
        }
    }

    // Starts spread over a few hours, at fractional seconds, so ranges start and end inside hours,
    // on their edges and across several: the store files entries by hour and checks each against
    // the range's exact ends. Same seeding as above.
    @Test("A range gives back the entries that started inside it, earliest first", .tags(.randomized))
    func aRangeGivesBackTheEntriesThatStartedInsideIt() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let hour = 3_600.0
            let entries = (0 ..< generator.integer(in: 0 ... 20)).map { _ in
                MigraineEntry(
                    start: Date(timeIntervalSince1970: generator.bernoulli(0.25)
                        ? Double(generator.integer(in: -2 ... 4)) * hour
                        : generator.uniform(in: -2 * hour ..< 4 * hour))
                )
            }
            let start = generator.bernoulli(0.25)
                ? Double(generator.integer(in: -2 ... 4)) * hour
                : generator.uniform(in: -2 * hour ..< 4 * hour)
            let interval = DateInterval(
                start: Date(timeIntervalSince1970: start),
                duration: generator.uniform(in: 0 ..< 3 * hour)
            )
            let expected = entries.filter { interval.contains($0.start) }

            await withTestContainer {
                Container.migraineLogStore.useProduction()

                let sut = Container.migraineLogStore()
                var actual: [MigraineEntry] = []
                do {
                    for entry in entries {
                        try await sut.append(entry).execute()
                    }
                    actual = try await sut.entries(in: interval).execute()
                } catch {
                    Issue.record(error, "seed \(seed)")
                }

                // Entries that started at the same moment come back in no set order, so the order
                // is pinned through the starts and the entries as a set.
                #expect(actual.map(\.start) == expected.map(\.start).sorted(), "seed \(seed)")
                #expect(Set(actual) == Set(expected), "seed \(seed)")
            }
        }
    }
}
