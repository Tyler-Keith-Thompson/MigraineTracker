// Property tests: any state and any pair of states give what a plain table of the cases gives. See
// MigraineLogStateTests.swift for hand-worked cases.

import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import MigraineLogging

@Suite("MigraineLogging: state properties", .timeLimit(.minutes(1)))
struct MigraineLogStatePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // States hold one of two entries, so the same case with another entry comes up as often as the
    // same state.
    @Test("Any states give what a table of the cases gives", .tags(.randomized))
    func anyStatesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let entries = [
                MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320)),
                MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_380))
            ]
            func draw() -> (case: Int, entry: Int) {
                (generator.integer(in: 0 ... 7), generator.integer(in: 0 ... 1))
            }
            func state(_ drawn: (case: Int, entry: Int)) -> MigraineLogState {
                let entry = entries[drawn.entry]
                let states: [MigraineLogState] = [
                    .ready, .saving(entry), .logged(entry), .kept(entry), .removing(entry), .removed(entry), .notRemoved(entry), .failed(entry)
                ]
                return states[drawn.case]
            }
            let current = draw()
            let expected = draw()
            let desired = draw()
            // A case without an entry is the same state whichever entry was drawn for it.
            let holdsAnEntry = [false, true, true, true, true, true, true, true]
            let sameState = current.case == expected.case && (!holdsAnEntry[current.case] || current.entry == expected.entry)
            let entry = entries[current.entry]
            let expectedChangesTheLog = [2, 5].contains(current.case)
            let expectedIsBusy = [1, 4].contains(current.case)
            let expectedUndoable: MigraineEntry? = [2, 4].contains(current.case) ? entry : nil
            let expectedUnkept: MigraineEntry? = [1, 2, 4].contains(current.case) ? entry : nil
            let expectedAnswersATap = [2, 5, 6, 7].contains(current.case)
            let expectedAfter = sameState ? state(desired) : state(current)
            var sut = state(current)

            let actualExchanged = sut.compareExchange(expected: state(expected), desired: state(desired))

            #expect(state(current).changesTheLog == expectedChangesTheLog, "seed \(seed)")
            #expect(state(current).isBusy == expectedIsBusy, "seed \(seed)")
            #expect(state(current).undoable == expectedUndoable, "seed \(seed)")
            #expect(state(current).unkept == expectedUnkept, "seed \(seed)")
            #expect(state(current).answersATap == expectedAnswersATap, "seed \(seed)")
            #expect(actualExchanged == sameState, "seed \(seed)")
            #expect(sut == expectedAfter, "seed \(seed)")
        }
    }
}
