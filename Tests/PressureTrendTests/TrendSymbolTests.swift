import Foundation
import Testing
@testable import PressureTrend

@Suite
struct TrendSymbolTests {
    @Test(arguments: [
        (PressureTendency.Trend.rising, "arrow.up.right", "\u{2197}\u{FE0E}", "Pressure rising"),
        (.steady, "arrow.right", "\u{2192}", "Pressure steady"),
        (.falling, "arrow.down.right", "\u{2198}\u{FE0E}", "Pressure falling"),
        (.fallingFast, "arrow.down", "\u{2193}", "Pressure falling fast")
    ])
    func aTrendsArrowSlopesTheWayThePressureGoes(trend: PressureTendency.Trend, symbolName: String, arrow: String, phrase: String) {
        #expect(trend.symbolName == symbolName)
        #expect(trend.arrow == arrow)
        #expect(trend.phrase == phrase)
    }

    @Test func anUnknownTrendHasNoArrow() {
        let trend = PressureTendency.Trend.unknown

        #expect(trend.symbolName == nil)
        #expect(trend.arrow == nil)
        #expect(trend.phrase == "No pressure trend yet")
    }

    @Test func everyTrendDiffersByItsSymbolItsCharacterAndItsWords() {
        let trends = PressureTendency.Trend.allCases

        #expect(Set(trends.map(\.symbolName)).count == trends.count)
        #expect(Set(trends.map(\.arrow)).count == trends.count)
        #expect(Set(trends.map(\.phrase)).count == trends.count)
        #expect(trends.compactMap(\.symbolName).allSatisfy { $0.hasPrefix("arrow.") })
    }

    // The legend writes these two sizes, so they must be where the trend turns.
    @Test func theTrendTurnsAtTheSizesItNames() {
        let move = PressureTendency.Trend.smallestMove.converted(to: .hectopascals).value
        let fast = PressureTendency.Trend.fastFall.converted(to: .hectopascals).value

        #expect(PressureTendency.Trend(threeHourChange: move) == .rising)
        #expect(PressureTendency.Trend(threeHourChange: move.nextDown) == .steady)
        #expect(PressureTendency.Trend(threeHourChange: -move) == .falling)
        #expect(PressureTendency.Trend(threeHourChange: (-fast).nextUp) == .falling)
        #expect(PressureTendency.Trend(threeHourChange: -fast) == .fallingFast)
    }
}
