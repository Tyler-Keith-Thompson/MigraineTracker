import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

@Suite
struct MigrainePredictorTests {
    @Test func withFourMigrainesLoggedNoModelIsFittedThoughTheExamplesCouldFitOneAndOneMoreIsNeeded() {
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
        let expected = MigrainePredictor.insufficientData(.migraines(remaining: 1))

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

    // Each of the person's devices fits its own model from the same synced history rather than
    // receive one: the fit's seed and fdlibm's exponential make the two the same bits. Ten days of
    // hours, one in six before a migraine after a fall, the barometer's missing in one hour of three
    // (an iPad has none of its own, but holds the iPhone's synced readings).
    @Test func twoFitsOverTheSameExamplesGiveBitIdenticalModelsAndTheSameRisk() throws {
        func features(at hour: Int) -> TrainingExample.Features {
            let change = -Double(hour % 6) * 0.75
            return TrainingExample.Features(
                weather: .init(
                    level: 1_000 + Double(hour % 11) * 1.25,
                    rateOfChange: change / 3,
                    threeHourChange: change,
                    sixHourChange: hour % 5 == 0 ? nil : change * 1.5,
                    twelveHourChange: change * 2,
                    twentyFourHourChange: change * 2.5
                ),
                barometer: hour % 3 == 0 ? nil : .init(
                    level: 840 + Double(hour % 13) * 0.5,
                    rateOfChange: change / 4,
                    threeHourChange: change * 0.75,
                    sixHourChange: nil,
                    twelveHourChange: change * 1.75,
                    twentyFourHourChange: nil
                )
            )
        }
        let examples = (0 ..< 240).map { hour in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(at: hour), label: hour % 6 == 5)
        }
        func model(_ predictor: MigrainePredictor) -> LogisticRegression? {
            guard case .logisticRegression(let model) = predictor else { return nil }
            return model
        }
        let now = features(at: 245)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let expected = MigrainePredictor(examples: examples, migrainesLogged: 12)
        let expectedModel = try #require(model(expected))
        let expectedRisk = MigraineRisk(probability: expectedModel.probability(of: now), migrainesLogged: 12)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 12)

        let actualModel = try #require(model(actual))
        let actualRisk = MigraineRisk(probability: actualModel.probability(of: now), migrainesLogged: 12)
        #expect(try encoder.encode(actual) == encoder.encode(expected))
        #expect(actualModel.weights.map(\.bitPattern) == expectedModel.weights.map(\.bitPattern))
        #expect(actualModel.bias.bitPattern == expectedModel.bias.bitPattern)
        #expect(actualRisk.probability.bitPattern == expectedRisk.probability.bitPattern)
        #expect(actualRisk.level == expectedRisk.level)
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

    @Test func aModelThatCannotBeFittedForWantOfHoursBeforeAMigraineSaysSo() {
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
        let expected = MigrainePredictor.insufficientData(.migraineHours)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 12)

        #expect(actual == expected)
    }

    // Five migraines, but the history holds only 23 hours before them: too few to fit to.
    @Test func fewerThanADayOfHoursBeforeMigrainesFitsNoModel() {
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
        let expected = MigrainePredictor.insufficientData(.migraineHours)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 5)

        #expect(actual == expected)
    }

    @Test func noExamplesFitNoModel() {
        let examples: [TrainingExample] = []
        let expected = MigrainePredictor.insufficientData(.migraineHours)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 5)

        #expect(actual == expected)
    }

    // No migraines at all, the boundaries either side of none and of the five needed.
    @Test(arguments: [(0, 5), (1, 4), (3, 2), (4, 1)])
    func withFewerThanFiveMigrainesThePredictorSaysHowManyMoreAreNeeded(migrainesLogged: Int, remaining: Int) {
        let examples: [TrainingExample] = []
        let expected = MigrainePredictor.insufficientData(.migraines(remaining: remaining))

        let actual = MigrainePredictor(examples: examples, migrainesLogged: migrainesLogged)

        #expect(actual == expected)
    }

    // A property against a naive reference: below five migraines the predictor always asks for the
    // rest, and from five, with no examples to fit to, always for the hours before them.
    @Test func thePredictorWantsMigrainesBelowFiveAndHoursFromFiveWithNothingToFitTo() {
        let examples: [TrainingExample] = []
        let expected = (0 ... 40).map { count in
            count < 5 ? MigrainePredictor.insufficientData(.migraines(remaining: 5 - count)) : .insufficientData(.migraineHours)
        }

        let actual = (0 ... 40).map { MigrainePredictor(examples: examples, migrainesLogged: $0) }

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
        let expected: [RiskLevel] = [.high, .moderate]

        let actual = [falling, steady].map { MigraineRisk(probability: model.probability(of: $0), migrainesLogged: 9).level }

        #expect(actual == expected)
    }

    @Test func aStoredPredictorDecodesToTheSamePredictor() throws {
        var weights = [Double](repeating: 0, count: 224)
        weights[5] = -0.75
        let expected = [
            MigrainePredictor.insufficientData(.migraines(remaining: 3)),
            .insufficientData(.migraineHours),
            .logisticRegression(LogisticRegression(
                featureSet: .pressureAndConditions,
                scaler: StandardScaler(
                    means: Array(repeating: 2, count: 112),
                    deviations: Array(repeating: 3, count: 112),
                    varies: (0 ..< 224).map { $0 % 3 != 0 }
                ),
                weights: weights,
                bias: -1.5
            ))
        ]

        let actual = try JSONDecoder().decode([MigrainePredictor].self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    @Test func anAssessmentsLevelIsItsRisksOrNone() {
        let risk = MigraineRisk(probability: 0.6, migrainesLogged: 5)
        let expected: [RiskLevel?] = [.moderate, nil, nil, nil, nil]

        let actual = [
            RiskAssessment.risk(risk),
            .insufficientData(.migraines(remaining: 2)),
            .insufficientData(.migraineHours),
            .noRecentWeather,
            .unavailable
        ].map(\.level)

        #expect(actual == expected)
    }
}

@Suite
struct MigraineRiskTests {
    // Each cut point and either side of it.
    @Test func aRisksLevelIsTheLevelItsProbabilityFallsIn() {
        let probabilities = [0, 0.4999, 0.5, 0.7499, 0.75, 1]
        let expected: [RiskLevel] = [.low, .low, .moderate, .moderate, .high, .high]

        let actual = probabilities.map { MigraineRisk(probability: $0, migrainesLogged: 6).level }

        #expect(actual == expected)
    }

    @Test func aRiskKeepsItsProbabilityAndTheMigrainesLogged() {
        let expectedProbability = 0.625
        let expectedMigraines = 11

        let actual = MigraineRisk(probability: 0.625, migrainesLogged: 11)

        #expect(actual.probability == expectedProbability)
        #expect(actual.migrainesLogged == expectedMigraines)
    }
}
