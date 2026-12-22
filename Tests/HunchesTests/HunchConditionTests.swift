import Foundation
import Generators
import Hunches
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

struct HunchConditionTests {
    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func aThresholdThatIsntFiniteThrowsNonFiniteThreshold(threshold: Double) {
        let expected = InvalidHunchCondition.nonFiniteThreshold

        #expect(throws: expected) {
            try HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: threshold)
        }
    }

    @Test(arguments: [HunchCondition.Measure.threeHourChange, .sixHourChange, .twelveHourChange, .twentyFourHourChange])
    func aChangeBelowZeroThrowsNegativeChange(measure: HunchCondition.Measure) {
        let expected = InvalidHunchCondition.negativeChange

        #expect(throws: expected) {
            try HunchCondition(series: .temperature, measure: measure, direction: .atOrBelow, threshold: -0.1)
        }
    }

    @Test func aChangeOfZeroIsAThreshold() throws {
        let expected = 0.0

        let actual = try HunchCondition(series: .temperature, measure: .threeHourChange, direction: .atOrAbove, threshold: 0).threshold

        #expect(actual == expected)
    }

    @Test func aLevelBelowZeroIsAThreshold() throws {
        let expected = -5.0

        let actual = try HunchCondition(series: .temperature, measure: .level, direction: .atOrBelow, threshold: -5).threshold

        #expect(actual == expected)
    }

    @Test func aLevelAtOrBelowHoldsAtTheThresholdAndUnderIt() throws {
        let sut = try HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4)

        #expect(sut.holds(at: 1_002.4))
        #expect(sut.holds(at: 990))
        #expect(!sut.holds(at: 1_002.41))
    }

    @Test func aLevelAtOrAboveHoldsAtTheThresholdAndOverIt() throws {
        let sut = try HunchCondition(series: .usAirQualityIndex, measure: .level, direction: .atOrAbove, threshold: 101)

        #expect(sut.holds(at: 101))
        #expect(sut.holds(at: 150))
        #expect(!sut.holds(at: 100.9))
    }

    @Test func aFallingChangeHoldsAtAFallOfTheThresholdOrMore() throws {
        let sut = try HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11.1)

        #expect(sut.holds(at: -11.1))
        #expect(sut.holds(at: -15))
        #expect(!sut.holds(at: -11))
        #expect(!sut.holds(at: 11.1))
    }

    @Test func aRisingChangeHoldsAtARiseOfTheThresholdOrMore() throws {
        let sut = try HunchCondition(series: .relativeHumidity, measure: .sixHourChange, direction: .atOrAbove, threshold: 20)

        #expect(sut.holds(at: 20))
        #expect(sut.holds(at: 35))
        #expect(!sut.holds(at: 19.9))
        #expect(!sut.holds(at: -20))
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func noConditionHoldsAtAValueThatIsntFinite(value: Double) throws {
        let below = try HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 1_000)
        let above = try HunchCondition(series: .barometer, measure: .level, direction: .atOrAbove, threshold: 1_000)

        #expect(!below.holds(at: value))
        #expect(!above.holds(at: value))
    }

    @Test func eachMeasuresHoursAreItsSpan() {
        let expected: [Int?] = [nil, 3, 6, 12, 24]

        let actual = HunchCondition.Measure.allCases.map(\.hours)

        #expect(actual == expected)
    }

    @Test(.tags(.randomized))
    func aConditionHoldsWhereTheReferenceSaysItDoes() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 500, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let isLevel = generator.bernoulli(0.5)
            let measure: HunchCondition.Measure = isLevel ? .level : .sixHourChange
            let direction: HunchCondition.Direction = generator.bernoulli(0.5) ? .atOrBelow : .atOrAbove
            let threshold = isLevel ? generator.uniform(in: -50.0 ..< 50.0) : generator.uniform(in: 0.0 ..< 50.0)
            let value = generator.uniform(in: -60.0 ..< 60.0)
            let sut = try? HunchCondition(series: .temperature, measure: measure, direction: direction, threshold: threshold)
            // A change falls by the threshold or more, or rises by it or more; a level sits on one side.
            let bound = isLevel || direction == .atOrAbove ? threshold : -threshold
            let expected = direction == .atOrBelow ? value <= bound : value >= bound

            let actual = sut?.holds(at: value)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
