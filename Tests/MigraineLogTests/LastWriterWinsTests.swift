import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

// The rule two of the person's devices settle an entry's versions by: a tombstone over an entry,
// then the later change, then the plaintext that sorts later, byte by byte.
@Suite
struct LastWriterWinsTests {
    @Test func theLaterChangeWins() {
        let earlier = EntryVersion(modified: 10, isDeleted: false, plaintext: Data([9]))
        let later = EntryVersion(modified: 11, isDeleted: false, plaintext: Data([1]))
        let expected = [true, false]

        let actual = [LastWriterWins.prefers(later, over: earlier), LastWriterWins.prefers(earlier, over: later)]

        #expect(actual == expected)
    }

    @Test func aTombstoneWinsOverAnEntryChangedLater() {
        let tombstone = EntryVersion(modified: 10, isDeleted: true, plaintext: Data([1]))
        let edit = EntryVersion(modified: 99, isDeleted: false, plaintext: Data([9]))
        let expected = [true, false]

        let actual = [LastWriterWins.prefers(tombstone, over: edit), LastWriterWins.prefers(edit, over: tombstone)]

        #expect(actual == expected)
    }

    @Test func anEntrySealedBeforeEntriesWereSyncedLosesToAnyChange() {
        let unversioned = EntryVersion(modified: nil, isDeleted: false, plaintext: Data([9]))
        let changed = EntryVersion(modified: -1_000_000_000, isDeleted: false, plaintext: Data([1]))
        let expected = [true, false]

        let actual = [LastWriterWins.prefers(changed, over: unversioned), LastWriterWins.prefers(unversioned, over: changed)]

        #expect(actual == expected)
    }

    @Test func equalTimesFallToThePlaintextThatSortsLater() {
        let lower = EntryVersion(modified: 5, isDeleted: false, plaintext: Data([1, 2]))
        let higher = EntryVersion(modified: 5, isDeleted: false, plaintext: Data([1, 3]))
        let expected = [true, false]

        let actual = [LastWriterWins.prefers(higher, over: lower), LastWriterWins.prefers(lower, over: higher)]

        #expect(actual == expected)
    }

    @Test func aVersionNeverTakesItsOwnPlace() {
        let version = EntryVersion(modified: 5, isDeleted: false, plaintext: Data([1, 2]))
        let expected = false

        let actual = LastWriterWins.prefers(version, over: version)

        #expect(actual == expected)
    }

    // A time that isn't a number sorts by IEEE's total order, so two devices still agree.
    @Test func aTimeThatIsNotANumberStillGivesOneWinner() {
        let notANumber = EntryVersion(modified: .nan, isDeleted: false, plaintext: Data([1]))
        let number = EntryVersion(modified: 5, isDeleted: false, plaintext: Data([1]))
        let expected = true

        let actual = LastWriterWins.prefers(notANumber, over: number) != LastWriterWins.prefers(number, over: notANumber)

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Versions draw their time from a few values, so ties happen, and
    // their plaintext from a few short byte strings, so equal versions happen too.
    @Test("Merging versions in any order keeps the one a naive sort puts last", .tags(.randomized))
    func mergingVersionsInAnyOrderKeepsTheOneANaiveSortPutsLast() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let times: [Double?] = [nil, 1, 2, 3]
            let versions = (0 ..< generator.integer(in: 1 ... 6)).map { _ in
                EntryVersion(
                    modified: times[generator.integer(in: 0 ... times.count - 1)],
                    isDeleted: generator.bernoulli(0.25),
                    plaintext: Data((0 ..< generator.integer(in: 0 ... 2)).map { _ in UInt8(generator.integer(in: 0 ... 2)) })
                )
            }
            // The reference: sorted by deleted, then the time (none first), then the plaintext's bytes.
            let expected = versions.max { lhs, rhs in
                if lhs.isDeleted != rhs.isDeleted { return !lhs.isDeleted }
                let lhsTime = lhs.modified ?? -.infinity
                let rhsTime = rhs.modified ?? -.infinity
                if lhsTime != rhsTime { return lhsTime < rhsTime }
                return [UInt8](lhs.plaintext).lexicographicallyPrecedes([UInt8](rhs.plaintext))
            }
            // A Fisher-Yates shuffle through the generator's own draws.
            var shuffled = versions
            for index in shuffled.indices.dropLast().reversed() {
                shuffled.swapAt(index, generator.integer(in: index ... shuffled.count - 1))
            }

            let actual = shuffled.dropFirst().reduce(shuffled[0]) { kept, arriving in
                LastWriterWins.prefers(arriving, over: kept) ? arriving : kept
            }

            #expect(actual == expected)
        }
    }
}
