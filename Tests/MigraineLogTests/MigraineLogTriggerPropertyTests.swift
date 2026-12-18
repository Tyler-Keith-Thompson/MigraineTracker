// Property tests against a naive reference: whatever triggers an entry holds, it is sealed and opened
// back with them unchanged, and appends, changes of triggers and removals keep what an array would.
// Each test is self-contained; see MigraineLogStoreTests.swift.

import Afluent
import DependencyInjection
import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

@Suite("MigraineLog: triggers' properties", .timeLimit(.minutes(1)))
struct MigraineLogTriggerPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Each listed trigger is in or out by a coin, and the named one
    // is absent, or up to 1 to 64 bytes of letters of one to four bytes each.
    @Test("Every set of triggers is sealed and opened back unchanged", .tags(.randomized))
    func everySetOfTriggersIsSealedAndOpenedBackUnchanged() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let alphabet: [Character] = ["a", "Z", " ", "é", "日", "🙂"]
            let entries = (0 ..< generator.integer(in: 1 ... 8)).map { index in
                let common = Set(Trigger.allCases.filter { _ in generator.bernoulli(0.5) })
                // Letters drawn until the next would take the name past its bytes; a name of spaces
                // alone, or none, leaves no named trigger.
                var name = ""
                if generator.bernoulli(0.5) {
                    let byteCount = generator.integer(in: 1 ... 64)
                    for _ in 0 ..< 64 {
                        let next = String(alphabet[generator.integer(in: 0 ... alphabet.count - 1)])
                        guard name.utf8.count + next.utf8.count <= byteCount else { break }
                        name += next
                    }
                }
                return MigraineEntry(
                    id: UUID(),
                    start: Date(timeIntervalSince1970: Double(index) * 1_000),
                    end: nil,
                    severity: nil,
                    triggers: Triggers(common, other: try? TriggerName(name))
                )
            }
            let expected = entries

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

                #expect(actual == expected, "seed \(seed)")
            }
        }
    }

    // Appends, changes of triggers and removals in a random order, against an array kept by hand: a
    // change gives every entry with the identifier the triggers or, when there is none, throws
    // entryNotFound and changes nothing; a removal as in MigraineLogPropertyTests. A change or a
    // removal picks a kept entry most of the time, and one never kept otherwise; the starts crowd a
    // few hours so most open an hour holding other entries. Same seeding as above.
    @Test("Appends, changes of triggers and removals keep what an array would", .tags(.randomized))
    func appendsChangesAndRemovalsKeepWhatAnArrayWould() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let names = [try TriggerName("Perfume"), try TriggerName(String(repeating: "é", count: 32))]
        enum Step {
            case append(MigraineEntry)
            case update(MigraineEntry, Triggers)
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
                let draw = generator.integer(in: 0 ... 2)
                if made.isEmpty || draw == 0 {
                    let start = generator.bernoulli(0.25)
                        ? Double(generator.integer(in: -1 ... 2)) * hour
                        : generator.uniform(in: -hour ..< 2 * hour)
                    let entry = MigraineEntry(start: Date(timeIntervalSince1970: start))
                    made.append(entry)
                    steps.append(.append(entry))
                } else {
                    let target = generator.bernoulli(0.9)
                        ? made[generator.integer(in: 0 ... made.count - 1)]
                        : MigraineEntry(start: Date(timeIntervalSince1970: generator.uniform(in: -hour ..< 2 * hour)))
                    if draw == 1 {
                        let common = Set(Trigger.allCases.filter { _ in generator.bernoulli(0.3) })
                        let other = generator.bernoulli(0.5) ? names[generator.integer(in: 0 ... 1)] : nil
                        steps.append(.update(target, Triggers(common, other: other)))
                    } else {
                        steps.append(.remove(target))
                    }
                }
            }
            return steps
        }
        func naive(_ steps: [Step]) -> (entries: [MigraineEntry], errors: [MigraineLogError?]) {
            var entries: [MigraineEntry] = []
            var errors: [MigraineLogError?] = []
            for step in steps {
                switch step {
                case .append(let entry):
                    entries.append(entry)
                case .update(let entry, let triggers):
                    let found = entries.contains { $0.id == entry.id }
                    entries = entries.map { $0.id == entry.id ? $0.replacingTriggers(with: triggers) : $0 }
                    errors.append(found ? nil : .entryNotFound)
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
                        case .update(let entry, let triggers):
                            do {
                                try await sut.updateTriggers(of: entry, to: triggers).execute()
                                actualErrors.append(nil)
                            } catch let error as MigraineLogError {
                                actualErrors.append(error)
                            }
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
