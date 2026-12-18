import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

@Suite
struct MigrainePredictorTests {
    @Test func withFourMigrainesLoggedTheRuleDecidesThoughTheExamplesCouldFitAModel() {
        let examples = (0 ..< 240).map { hour in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: -Double(hour % 6),
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour % 6 == 5
            )
        }
        let expected = MigrainePredictor.pressureDropRule

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 4)

        #expect(actual == expected)
    }

    @Test func withFiveMigrainesLoggedTheModelFittedWithTheSeedDecides() throws {
        let examples = (0 ..< 240).map { hour in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: -Double(hour % 6),
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour % 6 == 5
            )
        }
        let expected = MigrainePredictor.logisticRegression(try LogisticRegression(fitting: examples, featureSet: .pressure, seed: 52))

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 5)

        #expect(actual == expected)
    }

    @Test func theModelIsFittedWithTheSeedGiven() throws {
        let examples = (0 ..< 240).map { hour in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: -Double(hour % 6),
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour % 6 == 5
            )
        }
        let expected = MigrainePredictor.logisticRegression(try LogisticRegression(fitting: examples, featureSet: .pressure, seed: 7))

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 5, seed: 7)

        #expect(actual == expected)
    }

    // The same examples, conditions and all: with 29 migraines logged the model weighs the pressure
    // alone, and from 30 the conditions too.
    @Test(arguments: [(29, FeatureSet.pressure), (30, .pressureAndConditions), (31, .pressureAndConditions)])
    func theModelWeighsTheConditionsFromThirtyMigraines(migrainesLogged: Int, featureSet: FeatureSet) throws {
        func features(at hour: Int) -> TrainingExample.Features {
            let humidity = TrainingExample.ConditionFeatures(
                threeHourChange: Double(hour % 5),
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            )
            return TrainingExample.Features(
                weather: .init(
                    level: 1_010,
                    rateOfChange: 0,
                    threeHourChange: -Double(hour % 6),
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil,
                conditions: .init(relativeHumidity: humidity)
            )
        }
        let examples = (0 ..< 240).map { hour in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(at: hour), label: hour % 6 == 5)
        }
        let expected = MigrainePredictor.logisticRegression(try LogisticRegression(fitting: examples, featureSet: featureSet, seed: 52))

        let actual = MigrainePredictor(examples: examples, migrainesLogged: migrainesLogged)

        #expect(actual == expected)
    }

    @Test func aModelThatCannotBeFittedLeavesTheRuleToDecide() {
        let examples = (0 ..< 48).map { hour in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected = MigrainePredictor.pressureDropRule

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 12)

        #expect(actual == expected)
    }

    // Five migraines, but the history holds only 23 hours before them: too few to fit to.
    @Test func fewerThanADayOfHoursBeforeMigrainesLeavesTheRuleToDecide() {
        let examples = (0 ..< 240).map { hour in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: -Double(hour % 6),
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour < 23
            )
        }
        let expected = MigrainePredictor.pressureDropRule

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 5)

        #expect(actual == expected)
    }

    @Test func noExamplesLeaveTheRuleToDecide() {
        let examples: [TrainingExample] = []
        let expected = MigrainePredictor.pressureDropRule

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 5)

        #expect(actual == expected)
    }

    @Test func theRulesRiskSaysTheRuleDecidedAndHowManyMigrainesWereLogged() {
        let features = TrainingExample.Features(
            weather: .init(level: 1_004, rateOfChange: -1, threeHourChange: -3, sixHourChange: -5, twelveHourChange: -6.5, twentyFourHourChange: nil),
            barometer: nil
        )
        let expected = MigraineRisk(level: .high, basis: .pressureDropRule, migrainesLogged: 2)

        let actual = MigrainePredictor.pressureDropRule.risk(for: features, migrainesLogged: 2)

        #expect(actual == expected)
    }

    // A weight of -1 on the three-hour change, scaled by 1 around 0: a fall of ln 3 hPa gives three
    // quarters, a high risk, and no change a half, a moderate one.
    @Test func theModelsRiskIsTheLevelOfItsProbability() {
        var weights = [Double](repeating: 0, count: 24)
        weights[2] = -1
        let model = LogisticRegression(
            featureSet: .pressure,
            scaler: StandardScaler(
                means: Array(repeating: 0, count: 12),
                deviations: Array(repeating: 1, count: 12),
                varies: Array(repeating: true, count: 24)
            ),
            weights: weights,
            bias: 0
        )
        let falling = TrainingExample.Features(
            weather: .init(
                level: 0,
                rateOfChange: nil,
                threeHourChange: -log(3) - 1e-9,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil
        )
        let steady = TrainingExample.Features(
            weather: .init(level: 0, rateOfChange: nil, threeHourChange: 0, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil),
            barometer: nil
        )
        let expected = [
            MigraineRisk(level: .high, basis: .logisticRegression(probability: model.probability(of: falling)), migrainesLogged: 9),
            MigraineRisk(level: .moderate, basis: .logisticRegression(probability: 0.5), migrainesLogged: 9)
        ]

        let sut = MigrainePredictor.logisticRegression(model)
        let actual = [sut.risk(for: falling, migrainesLogged: 9), sut.risk(for: steady, migrainesLogged: 9)]

        #expect(actual == expected)
    }

    @Test func aStoredPredictorDecodesToTheSamePredictor() throws {
        var weights = [Double](repeating: 0, count: 90)
        weights[5] = -0.75
        let expected = [
            MigrainePredictor.pressureDropRule,
            .logisticRegression(LogisticRegression(
                featureSet: .pressureAndConditions,
                scaler: StandardScaler(
                    means: Array(repeating: 2, count: 45),
                    deviations: Array(repeating: 3, count: 45),
                    varies: (0 ..< 90).map { $0 % 3 != 0 }
                ),
                weights: weights,
                bias: -1.5
            ))
        ]

        let actual = try JSONDecoder().decode([MigrainePredictor].self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    @Test func anAssessmentsLevelIsItsRisksOrNone() {
        let risk = MigraineRisk(level: .moderate, basis: .pressureDropRule, migrainesLogged: 0)
        let expected: [RiskLevel?] = [.moderate, nil, nil]

        let actual = [RiskAssessment.risk(risk), .noRecentWeather, .unavailable].map(\.level)

        #expect(actual == expected)
    }
}
