import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import MigraineRiskService

// The logging start is when the person began logging: the earliest start of any entry, whatever its
// kind.
@Suite
struct MigraineEntryLoggingStartTests {
    @Test func noEntriesHaveNoLoggingStart() {
        let entries: [MigraineEntry] = []

        let actual = entries.loggingStart

        #expect(actual == nil)
    }

    @Test func oneEntrysStartIsTheLoggingStart() {
        let expected = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [MigraineEntry(start: expected)]

        let actual = entries.loggingStart

        #expect(actual == expected)
    }

    // A headache logged before the first migraine starts the log: the migraine-free hours after it
    // are hours the person was logging.
    @Test func theEarliestEntryOfAnyKindStartsTheLogInAnyOrder() throws {
        let expected = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            MigraineEntry(start: expected.addingTimeInterval(86_400)),
            MigraineEntry(start: expected, kind: .headache),
            MigraineEntry(start: expected.addingTimeInterval(3_600), kind: .jointPain(.knees))
        ]

        let actual = entries.loggingStart

        #expect(actual == expected)
    }

    @Test("The logging start is the reference's earliest start", .tags(.randomized))
    func theLoggingStartIsTheReferences() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let entries = (0 ..< generator.integer(in: 0 ... 12)).map { _ in
                MigraineEntry(
                    start: Date(timeIntervalSince1970: Double(generator.integer(in: 1_797_000_000 ... 1_798_000_000))),
                    kind: generator.bernoulli(0.5) ? .migraine : .headache
                )
            }
            var expected: Date?
            for entry in entries where expected.map({ entry.start < $0 }) ?? true {
                expected = entry.start
            }

            let actual = entries.loggingStart

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
