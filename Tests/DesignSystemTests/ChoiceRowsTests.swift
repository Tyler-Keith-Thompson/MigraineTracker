import DesignSystem
import Generators
import PropertyBased
import Sampling
import SwiftUI
import Testing

// How ChoiceRows splits its choices into rows: hand-worked cases, the edges, then a property against
// a naive reference that deals the positions out one at a time.
@Suite
struct ChoiceRowsTests {
    @Test("Five choices two to a row fill two rows and leave one in the last")
    func fiveChoicesTwoToARow() {
        let expected = [0 ..< 2, 2 ..< 4, 4 ..< 5]

        let actual = ChoiceRows<Int, EmptyView>.rows(count: 5, columns: 2)

        #expect(actual == expected)
    }

    @Test("Four choices four to a row make one row")
    func fourChoicesFourToARow() {
        let expected = [0 ..< 4]

        let actual = ChoiceRows<Int, EmptyView>.rows(count: 4, columns: 4)

        #expect(actual == expected)
    }

    @Test("One to a row makes a row for each choice")
    func oneToARow() {
        let expected = [0 ..< 1, 1 ..< 2, 2 ..< 3]

        let actual = ChoiceRows<Int, EmptyView>.rows(count: 3, columns: 1)

        #expect(actual == expected)
    }

    @Test("No choices make no rows")
    func noChoices() {
        let expected: [Range<Int>] = []

        let actual = ChoiceRows<Int, EmptyView>.rows(count: 0, columns: 3)

        #expect(actual == expected)
    }

    @Test("One choice makes one row, however many go in a row")
    func oneChoice() {
        let expected = [0 ..< 1]

        let actual = ChoiceRows<Int, EmptyView>.rows(count: 1, columns: 4)

        #expect(actual == expected)
    }

    @Test("Fewer choices than a row holds make one short row")
    func fewerThanARow() {
        let expected = [0 ..< 2]

        let actual = ChoiceRows<Int, EmptyView>.rows(count: 2, columns: 4)

        #expect(actual == expected)
    }

    @Test("Fewer than one to a row counts as one", arguments: [0, -1, Int.min])
    func fewerThanOneColumn(columns: Int) {
        let expected = [0 ..< 1, 1 ..< 2]

        let actual = ChoiceRows<Int, EmptyView>.rows(count: 2, columns: columns)

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message.
    @Test("Any split deals the choices out in order as a naive count does", .tags(.randomized))
    func anySplitMatchesTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 40)
            let columns = generator.integer(in: -2 ... 8)
            let width = max(columns, 1)
            var expected: [Range<Int>] = []
            for position in 0 ..< count {
                if let last = expected.last, last.count < width {
                    expected[expected.count - 1] = last.lowerBound ..< position + 1
                } else {
                    expected.append(position ..< position + 1)
                }
            }

            let actual = ChoiceRows<Int, EmptyView>.rows(count: count, columns: columns)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}

extension Tag {
    @Tag static var randomized: Self
}
