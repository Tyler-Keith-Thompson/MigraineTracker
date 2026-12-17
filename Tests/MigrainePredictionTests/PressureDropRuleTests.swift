import Testing
import TrainingSetModule
@testable import MigrainePrediction

// Changes are in quarters of a hectopascal or exact tenths of the drop's edge, so each comparison
// is exact.
@Suite
struct PressureDropRuleTests {
    @Test func aDropOfSixHectopascalsInADayIsHigh() {
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_004,
                rateOfChange: -0.25,
                threeHourChange: -1,
                sixHourChange: -2,
                twelveHourChange: -3.5,
                twentyFourHourChange: -6
            ),
            barometer: nil
        )
        let expected = RiskLevel.high

        let actual = PressureDropRule.level(for: features)

        #expect(actual == expected)
    }

    @Test func aDropJustUnderSixHectopascalsIsLow() {
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_004,
                rateOfChange: -0.25,
                threeHourChange: -1,
                sixHourChange: -2,
                twelveHourChange: -3.5,
                twentyFourHourChange: (-6.0).nextUp
            ),
            barometer: nil
        )
        let expected = RiskLevel.low

        let actual = PressureDropRule.level(for: features)

        #expect(actual == expected)
    }

    @Test func aDropOfSixWithinAnyShorterSpanIsHigh() {
        let drops: [TrainingExample.SeriesFeatures] = [
            .init(level: 1_000, rateOfChange: -6, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil),
            .init(level: 1_000, rateOfChange: nil, threeHourChange: -6, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil),
            .init(level: 1_000, rateOfChange: nil, threeHourChange: nil, sixHourChange: -6.5, twelveHourChange: nil, twentyFourHourChange: nil),
            .init(level: 1_000, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: -7, twentyFourHourChange: -1)
        ]
        let expected = [RiskLevel](repeating: .high, count: drops.count)

        let actual = drops.map { PressureDropRule.level(for: TrainingExample.Features(weather: $0, barometer: nil)) }

        #expect(actual == expected)
    }

    @Test func aRiseOfSixIsLow() {
        let features = TrainingExample.Features(
            weather: .init(level: 1_020, rateOfChange: 1, threeHourChange: 3, sixHourChange: 4, twelveHourChange: 5, twentyFourHourChange: 6),
            barometer: nil
        )
        let expected = RiskLevel.low

        let actual = PressureDropRule.level(for: features)

        #expect(actual == expected)
    }

    @Test func noChangeKnownIsLow() {
        let features = TrainingExample.Features(
            weather: .init(level: 990, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil),
            barometer: nil
        )
        let expected = RiskLevel.low

        let actual = PressureDropRule.level(for: features)

        #expect(actual == expected)
    }

    // Charter D4 speaks of the weather series: the barometer moves with altitude, so a drive up a
    // mountain would read as a front.
    @Test func theBarometerDroppingDoesNotCount() {
        let features = TrainingExample.Features(
            weather: .init(level: 1_013, rateOfChange: 0, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0),
            barometer: .init(
                level: 900,
                rateOfChange: -40,
                threeHourChange: -100,
                sixHourChange: -100,
                twelveHourChange: -100,
                twentyFourHourChange: -100
            )
        )
        let expected = RiskLevel.low

        let actual = PressureDropRule.level(for: features)

        #expect(actual == expected)
    }
}
