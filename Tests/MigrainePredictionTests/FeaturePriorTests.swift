import Testing
@testable import MigrainePrediction

@Suite
struct FeaturePriorTests {
    // The pressure set's 22 numbers and their 22 missing indicators: falls over the last 3 and 24
    // hours (columns 2 and 5), over the next 24 (14) and to the low ahead (15) lean towards risk by
    // -0.1, the temperature's drop over the next 24 (18) by -0.05 and the humidity's rise over it (21)
    // by 0.05, each half a deviation wide; every other number and every indicator is 0, a quarter wide.
    @Test func thePressureSetsPriorsLeanOnlyTheFallsAndTheirSigns() {
        var expected = [FeaturePrior](repeating: FeaturePrior(mean: 0, deviation: 0.25), count: 44)
        expected[2] = FeaturePrior(mean: -0.1, deviation: 0.5)
        expected[5] = FeaturePrior(mean: -0.1, deviation: 0.5)
        expected[14] = FeaturePrior(mean: -0.1, deviation: 0.5)
        expected[15] = FeaturePrior(mean: -0.1, deviation: 0.5)
        expected[18] = FeaturePrior(mean: -0.05, deviation: 0.5)
        expected[21] = FeaturePrior(mean: 0.05, deviation: 0.5)

        let actual = FeaturePrior.priors(width: 44)

        #expect(actual == expected)
    }

    // The widest set adds the conditions' leans: the temperature's drop over the last 24 hours
    // (column 25) by -0.05 and the humidity's rise over it (37) by 0.05.
    @Test func theWidestSetAlsoLeansTheConditionsPastChanges() {
        var expected = [FeaturePrior](repeating: FeaturePrior(mean: 0, deviation: 0.25), count: 244)
        for column in [2, 5, 14, 15] {
            expected[column] = FeaturePrior(mean: -0.1, deviation: 0.5)
        }
        expected[18] = FeaturePrior(mean: -0.05, deviation: 0.5)
        expected[21] = FeaturePrior(mean: 0.05, deviation: 0.5)
        expected[25] = FeaturePrior(mean: -0.05, deviation: 0.5)
        expected[37] = FeaturePrior(mean: 0.05, deviation: 0.5)

        let actual = FeaturePrior.priors(width: 244)

        #expect(actual == expected)
    }
}
