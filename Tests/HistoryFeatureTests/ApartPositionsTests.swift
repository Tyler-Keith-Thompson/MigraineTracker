import Foundation
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// Where the symbols at the ends of the lines stand, so none covers another.
@Suite struct ApartPositionsTests {
    @Test(arguments: [
        // Nothing, and one alone, which only the bounds move.
        ([], []),
        ([50], [50]),
        ([-5], [0]),
        ([105], [100]),
        // Far enough apart already, the gap itself included.
        ([10, 30, 60], [10, 30, 60]),
        ([30, 10, 20], [30, 10, 20]),
        // Too close: each moved by half of what is missing.
        ([50, 54], [47, 57]),
        // Ending together: the first given stands first.
        ([50, 50, 50], [40, 50, 60]),
        // Pushed apart into a third, which moves too.
        ([50, 50, 56], [42, 52, 62]),
        // Held to the bounds at each end.
        ([0, 0], [0, 10]),
        ([100, 98], [100, 90])
    ] as [([CGFloat], [CGFloat])])
    func positionsMoveAsLittleAsKeepsThemAGapApart(positions: [CGFloat], expected: [CGFloat]) {
        let actual = positions.apart(by: 10, within: 0 ... 100)

        #expect(actual.count == expected.count)
        #expect(zip(actual, expected).allSatisfy { abs($0 - $1) < 0.001 }, "\(actual)")
    }

    @Test func moreThanFitStandEvenlyAcrossTheBounds() {
        let positions: [CGFloat] = [90, 90, 90, 0, 90]

        let actual = positions.apart(by: 40, within: 0 ... 100)

        #expect(actual == [25, 50, 75, 0, 100])
    }
}
