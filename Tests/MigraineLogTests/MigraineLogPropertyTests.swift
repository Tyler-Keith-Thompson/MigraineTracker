// Property tests against a naive reference: whatever entries are appended, each is sealed and opened
// back unchanged, and a range gives back exactly the reference's filter of them by
// `DateInterval.contains` on their start, earliest first; appends and removals keep what an array
// would. Each test is self-contained; see MigraineLogStoreTests.swift.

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
    func everyEntryIsSealedAndOpenedBackUnchanged() async throws {
        let name = try PainName("Sinus pain")
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let hour = 3_600.0
            let severities: [MigraineEntry.Severity?] = [nil, .mild, .moderate, .severe]
            let kinds: [PainKind] = [.migraine, .headache, .jointPain(nil), .jointPain(.knees), .backPain, .other(name: name)]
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
                    severity: severities[generator.integer(in: 0 ... 3)],
                    kind: kinds[generator.integer(in: 0 ... kinds.count - 1)]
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

    // Appends and removals in a random order, against an array kept by hand: an append adds the
    // entry unless it was ever added, removed since or not, a removal takes out every entry with its
    // identifier or, when there is none, throws entryNotFound and changes nothing. Some appends are of
    // an entry added before. A removal picks a kept entry most of the time, one already removed or
    // never kept otherwise, and the starts crowd a few hours so most calls open an hour holding other
    // entries. Same seeding as above.
    @Test("Appends and removals keep what an array would", .tags(.randomized))
    func appendsAndRemovalsKeepWhatAnArrayWould() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        enum Step {
            case append(MigraineEntry)
            case remove(MigraineEntry)
        }
        // Nested functions rather than inline, so each reads on its own: the steps a seed draws,
        // and the naive reference they run against.
        func steps(seed: UInt64) -> [Step] {
            var generator = Xoshiro256StarStar(seed: seed)
            let hour = 3_600.0
            var made: [MigraineEntry] = []
            var steps: [Step] = []
            for _ in 0 ..< generator.integer(in: 0 ... 30) {
                if made.isEmpty || generator.bernoulli(0.5) {
                    let start = generator.bernoulli(0.25)
                        ? Double(generator.integer(in: -1 ... 2)) * hour
                        : generator.uniform(in: -hour ..< 2 * hour)
                    let entry = MigraineEntry(start: Date(timeIntervalSince1970: start))
                    made.append(entry)
                    steps.append(.append(entry))
                } else if generator.bernoulli(0.2) {
                    steps.append(.append(made[generator.integer(in: 0 ... made.count - 1)]))
                } else if generator.bernoulli(0.9) {
                    steps.append(.remove(made[generator.integer(in: 0 ... made.count - 1)]))
                } else {
                    let start = generator.uniform(in: -hour ..< 2 * hour)
                    steps.append(.remove(MigraineEntry(start: Date(timeIntervalSince1970: start))))
                }
            }
            return steps
        }
        func naive(_ steps: [Step]) -> (entries: [MigraineEntry], errors: [MigraineLogError?]) {
            var entries: [MigraineEntry] = []
            var errors: [MigraineLogError?] = []
            var added: [MigraineEntry] = []
            for step in steps {
                switch step {
                case .append(let entry):
                    if !added.contains(where: { $0.id == entry.id }) {
                        added.append(entry)
                        entries.append(entry)
                    }
                case .remove(let entry):
                    let found = entries.contains { $0.id == entry.id }
                    entries.removeAll { $0.id == entry.id }
                    errors.append(found ? nil : .entryNotFound)
                }
            }
            return (entries, errors)
        }
        await propertyCheck(count: 100, input: seeds) { seed in
            let steps = steps(seed: seed)
            let (expectedEntries, expectedErrors) = naive(steps)

            await withTestContainer {
                Container.migraineLogStore.useProduction()

                let sut = Container.migraineLogStore()
                var actualEntries: [MigraineEntry] = []
                var actualErrors: [MigraineLogError?] = []
                do {
                    for step in steps {
                        switch step {
                        case .append(let entry):
                            try await sut.append(entry).execute()
                        case .remove(let entry):
                            do {
                                try await sut.remove(entry).execute()
                                actualErrors.append(nil)
                            } catch let error as MigraineLogError {
                                actualErrors.append(error)
                            }
                        }
                    }
                    actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    Issue.record(error, "seed \(seed)")
                }

                #expect(actualErrors == expectedErrors, "seed \(seed)")
                #expect(Set(actualEntries) == Set(expectedEntries), "seed \(seed)")
                #expect(actualEntries.count == expectedEntries.count, "seed \(seed)")
            }
        }
    }
}
