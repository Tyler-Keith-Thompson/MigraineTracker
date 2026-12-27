import Testing
@testable import MigrainePrediction

@Suite
struct FeaturePriorTests {
    // The first 22 numbers, the pressure and what follows the hour: falls over the last 3 and 24
    // hours (columns 2 and 5), over the next 24 (14) and to the low ahead (15) lean towards risk by
    // -0.1, the temperature's drop over the next 24 (18) by -0.05 and the humidity's rise over it (21)
    // by 0.05, each half a deviation wide; the rest are 0, a quarter wide, however many attacks.
    @Test(arguments: [1.0, 30])
    func thePressuresPriorsLeanOnlyTheFallsWhateverIsLogged(attacks: Double) {
        let varies = (0 ..< 430).map { $0 < 22 }
        var expected = [FeaturePrior](repeating: FeaturePrior(mean: 0, deviation: 0.25), count: 22)
        for column in [2, 5, 14, 15] {
            expected[column] = FeaturePrior(mean: -0.1, deviation: 0.5)
        }
        expected[18] = FeaturePrior(mean: -0.05, deviation: 0.5)
        expected[21] = FeaturePrior(mean: 0.05, deviation: 0.5)

        let actual = FeaturePrior.priors(varying: varies, attacks: attacks)

        #expect(actual == expected)
    }

    // Sixteen attacks give each group a variance of 0.004. The temperature's four changes (22 to 25)
    // vary and share it, 0.001 each, the last leaning by -0.05; the travel's (87 to 89) one number and
    // its indicator (302) take half each; the pressure's indicator (215 + 2) takes
    // it all, as the pressure's own numbers (0) keep a prior of their own.
    @Test func eachGroupsNumbersAndIndicatorsShareABudgetThatGrowsWithTheAttacks() {
        let columns = [0, 22, 23, 24, 25, 87, 217, 302]
        let varies = (0 ..< 430).map { columns.contains($0) }
        let expectedMeans = [0, 0, 0, 0, -0.05, 0, 0, 0]
        let expectedVariances = [0.0625, 0.001, 0.001, 0.001, 0.001, 0.002, 0.004, 0.002]

        let actual = FeaturePrior.priors(varying: varies, attacks: 16)

        #expect(actual.map(\.mean) == expectedMeans)
        #expect(zip(actual, expectedVariances).allSatisfy { abs($0.deviation * $0.deviation - $1) < 1e-12 }, "\(actual)")
    }

    // A budget of 0.2 for one number would be a deviation of 0.45.
    @Test func noNumberOfAGroupIsGivenMoreThanAQuarter() {
        let varies = (0 ..< 430).map { $0 == 87 }
        let expected = [FeaturePrior(mean: 0, deviation: 0.25)]

        let actual = FeaturePrior.priors(varying: varies, attacks: 800)

        #expect(actual == expected)
    }

    // The own kind's three (188 to 190), the headache's (194 to 196) and the first and last trigger
    // (206 and 214): the same however many attacks, each its own.
    @Test(arguments: [1.0, 30])
    func whatThePersonLoggedKeepsItsOwnWidths(attacks: Double) {
        let columns = [188, 189, 190, 194, 195, 196, 206, 214]
        let varies = (0 ..< 430).map { columns.contains($0) }
        let expected = [0.1, 0.02, 1, 0.1, 0.02, 1, 0.01, 0.01]

        let actual = FeaturePrior.priors(varying: varies, attacks: attacks)

        #expect(actual.allSatisfy { $0.mean == 0 })
        #expect(zip(actual.map { $0.deviation * $0.deviation }, expected).allSatisfy { abs($0 - $1) < 1e-12 }, "\(actual)")
    }

    @Test func everyNumberOfAVectorIsInAGroup() {
        #expect(FeatureGroup.columns.count == 215)
        #expect(FeatureGroup.columns.filter(\.isLogged).count == 27)
        #expect(FeatureGroup.columns.suffix(27).allSatisfy { $0.isLogged })
    }
}
