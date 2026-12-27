import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

@Suite
struct BayesianLogisticRegressionTests {
    @Test func fewerThanADayOfHoursThrowsTooFewHours() {
        let examples = (0 ..< 23).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: Double(hour % 3),
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour % 4 == 0
            )
        }

        #expect(throws: BayesianLogisticRegression.TrainingError.tooFewHours) {
            try BayesianLogisticRegression(fitting: examples)
        }
    }

    @Test func aDayOfHoursFits() throws {
        let examples = (0 ..< 24).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: Double(hour % 3),
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour % 4 == 0
            )
        }

        let sut = try BayesianLogisticRegression(fitting: examples)

        #expect(sut.usualProbability > 0 && sut.usualProbability < 1)
    }

    @Test(arguments: [false, true])
    func examplesOfOneLabelThrowOneLabel(label: Bool) {
        let examples = (0 ..< 48).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: Double(hour % 3),
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: label
            )
        }

        #expect(throws: BayesianLogisticRegression.TrainingError.oneLabel) {
            try BayesianLogisticRegression(fitting: examples)
        }
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func aFeatureThatIsNotFiniteThrowsNotFinite(value: Double) {
        let examples = (0 ..< 48).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: hour == 7 ? value : 0,
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour % 4 == 0
            )
        }

        #expect(throws: BayesianLogisticRegression.TrainingError.notFinite) {
            try BayesianLogisticRegression(fitting: examples)
        }
    }

    // Every feature the same in every hour, so only the intercept is fitted: 6 of 30 hours before a
    // migraine, each counting a 24th. Its mode b is where the log posterior's slope is 0,
    // (6 − 30 σ(b)) / 24 = b / 100, and its precision 30 σ(b)(1 − σ(b)) / 24 + 1/100, whose factor is
    // its square root. Every hour's risk is then the usual chance, σ(b / √(1 + π / (8 · precision))).
    @Test func withNothingVaryingTheInterceptAloneIsFittedToThePersonsRate() throws {
        let examples = (0 ..< 30).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: nil,
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour % 5 == 0
            )
        }
        func logistic(_ value: Double) -> Double { 1 / (1 + exp(-value)) }

        let sut = try BayesianLogisticRegression(fitting: examples)
        let mode = try #require(sut.weights.first)
        let slope = (6 - 30 * logistic(mode)) / 24 - mode / 100
        let precision = 30 * logistic(mode) * (1 - logistic(mode)) / 24 + 0.01
        let expectedUsual = logistic(mode / (1 + Double.pi / (8 * precision)).squareRoot())
        let actual = sut.risk(of: examples[3].features, migrainesLogged: 1)

        #expect(sut.weights.count == 1)
        #expect(abs(slope) < 1e-9)
        #expect(abs(sut.precision.packed[0] - precision.squareRoot()) < 1e-12)
        #expect(abs(sut.usualProbability - expectedUsual) < 1e-12)
        #expect(abs(actual.probability - expectedUsual) < 1e-12)
        #expect(actual.level == .low)
    }

    // The temperature and the barometer were missing from every hour the model was fitted to, so
    // their columns and their indicators never varied and are left out: an hour with them gives the
    // risk an hour without them does, however far from anything the training saw.
    @Test func featuresTheTrainingNeverSawDoNotMoveThePrediction() throws {
        func hour(change: Double, temperature: TrainingExample.ConditionFeatures?, barometer: Bool) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: 1_010 + change,
                    rateOfChange: change / 3,
                    threeHourChange: change,
                    sixHourChange: change,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: barometer ? .init(
                    level: 850,
                    rateOfChange: -4,
                    threeHourChange: -9,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ) : nil,
                conditions: .init(temperature: temperature)
            )
        }
        let examples = (0 ..< 240).map { (index: Int) -> TrainingExample in
            let before = index % 6 == 5
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(index) * 3_600),
                features: hour(change: before ? -5 : Double(index % 3), temperature: nil, barometer: false),
                label: before
            )
        }
        let warming = TrainingExample.ConditionFeatures(threeHourChange: 12, sixHourChange: 20, twelveHourChange: nil, twentyFourHourChange: -30)
        let sut = try BayesianLogisticRegression(fitting: examples)
        let expected = [
            sut.risk(of: hour(change: -5, temperature: nil, barometer: false), migrainesLogged: 40),
            sut.risk(of: hour(change: 1, temperature: nil, barometer: false), migrainesLogged: 40)
        ]

        let actual = [
            sut.risk(of: hour(change: -5, temperature: warming, barometer: true), migrainesLogged: 40),
            sut.risk(of: hour(change: 1, temperature: warming, barometer: true), migrainesLogged: 40)
        ]

        #expect(actual == expected)
        #expect(expected[0].probability != expected[1].probability)
    }

    // The rate and the three-hour change vary and nothing else does: two weights and the intercept,
    // and a factor of the three.
    @Test func onlyTheNumbersThatVariedAreFitted() throws {
        let examples = (0 ..< 240).map { (index: Int) -> TrainingExample in
            let change = -Double(index % 6)
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: change / 3,
                        threeHourChange: change,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: index % 6 == 5
            )
        }
        let expectedWeights = 3
        let expectedFactor = 6

        let sut = try BayesianLogisticRegression(fitting: examples)

        #expect(sut.weights.count == expectedWeights)
        #expect(sut.precision.packed.count == expectedFactor)
        #expect(sut.precision.isValid)
    }

    // The labels follow a cycle of 12 hours and the pressure one of 7, so the weather says nothing of
    // the migraines: the priors alone lean the risk, a fall above a rise, and not as far as a high
    // risk.
    @Test func withWeatherUnrelatedToTheMigrainesThePriorsLeanAFallAboveARiseAndNoFurtherThanModerate() throws {
        func hour(change: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: 1_010 + change,
                    rateOfChange: change / 3,
                    threeHourChange: change,
                    sixHourChange: change,
                    twelveHourChange: change,
                    twentyFourHourChange: change
                ),
                barometer: nil,
                forecast: .init(
                    pressure: .init(sixHourChange: change, twelveHourChange: change, twentyFourHourChange: change),
                    pressureLow: .init(change: min(change, 0) - 1, hoursToLow: 12)
                )
            )
        }
        let examples = (0 ..< 336).map { (index: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(index) * 3_600),
                features: hour(change: Double(index % 7) - 3),
                label: index % 12 < 2
            )
        }

        let sut = try BayesianLogisticRegression(fitting: examples)
        let fall = sut.risk(of: hour(change: -6), migrainesLogged: 28)
        let rise = sut.risk(of: hour(change: 6), migrainesLogged: 28)

        #expect(fall.probability > rise.probability)
        #expect(fall.level != .high)
        #expect(rise.level == .low)
    }

    // Two migraines in a week, each at the bottom of a front: the pressure swings 16 hPa over three
    // and a half days. Two migraines say little, so the risk is too early to tell everywhere, but a
    // fall into the next front's low already reads above the usual chance, and a rise reads low.
    @Test func twoMigrainesInAWeekGiveASensibleRiskThatIsTooEarlyToTell() throws {
        func level(_ hour: Int) -> Double {
            1_013 + 8 * cos(2 * Double.pi * Double(hour) / 84) + Double(hour % 5) * 0.3
        }
        func features(_ hour: Int) -> TrainingExample.Features {
            let now = level(hour)
            return TrainingExample.Features(
                weather: .init(
                    level: now,
                    rateOfChange: now - level(hour - 1),
                    threeHourChange: now - level(hour - 3),
                    sixHourChange: now - level(hour - 6),
                    twelveHourChange: now - level(hour - 12),
                    twentyFourHourChange: now - level(hour - 24)
                ),
                barometer: nil,
                forecast: .init(
                    pressure: .init(
                        sixHourChange: level(hour + 6) - now,
                        twelveHourChange: level(hour + 12) - now,
                        twentyFourHourChange: level(hour + 24) - now
                    ),
                    pressureLow: .init(change: (1 ... 24).map { level(hour + $0) - now }.min() ?? 0, hoursToLow: 1)
                )
            )
        }
        let starts = [42, 126]
        let examples = (0 ..< 170).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: features(hour),
                label: starts.contains { $0 > hour && $0 <= hour + 24 }
            )
        }

        let sut = try BayesianLogisticRegression(fitting: examples)
        let falling = sut.risk(of: features(1_036), migrainesLogged: 2)
        let rising = sut.risk(of: features(1_064), migrainesLogged: 2)
        let every = (1_000 ..< 1_084).map { sut.risk(of: features($0), migrainesLogged: 2) }

        #expect(falling.probability > sut.usualProbability)
        #expect(falling.level == .moderate)
        #expect(rising.level == .low)
        #expect(every.allSatisfy { $0.certainty == .tooEarlyToTell })
        #expect(every.allSatisfy { $0.interval.lowerBound > 0 && $0.interval.upperBound < 1 })
        #expect(every.allSatisfy { $0.level != .high })
        #expect(sut.usualProbability > 0.1 && sut.usualProbability < 0.5)
    }

    // The same fronts, one migraine at the bottom of each, over 2, 5 and 10 of them: the fall into a
    // low reads more sure with each, too early to tell at 2, an early sign at 5 and some evidence at
    // 10, and high once there are 5.
    @Test(arguments: [(2, RiskCertainty.tooEarlyToTell, RiskLevel.moderate), (5, .earlySign, .high), (10, .someEvidence, .high)])
    func moreMigrainesAfterFrontsMakeTheRiskAtAFallSurer(migraines: Int, expectedCertainty: RiskCertainty, expectedLevel: RiskLevel) throws {
        func level(_ hour: Int) -> Double {
            1_013 + 8 * cos(2 * Double.pi * Double(hour) / 84) + Double(hour % 5) * 0.3
        }
        func features(_ hour: Int) -> TrainingExample.Features {
            let now = level(hour)
            return TrainingExample.Features(
                weather: .init(
                    level: now,
                    rateOfChange: now - level(hour - 1),
                    threeHourChange: now - level(hour - 3),
                    sixHourChange: now - level(hour - 6),
                    twelveHourChange: now - level(hour - 12),
                    twentyFourHourChange: now - level(hour - 24)
                ),
                barometer: nil,
                forecast: .init(
                    pressure: .init(
                        sixHourChange: level(hour + 6) - now,
                        twelveHourChange: level(hour + 12) - now,
                        twentyFourHourChange: level(hour + 24) - now
                    ),
                    pressureLow: .init(change: (1 ... 24).map { level(hour + $0) - now }.min() ?? 0, hoursToLow: 1)
                )
            )
        }
        let starts = (0 ..< migraines).map { 42 + 84 * $0 }
        let examples = (0 ..< max(170, 84 * migraines + 24)).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: features(hour),
                label: starts.contains { $0 > hour && $0 <= hour + 24 }
            )
        }

        let sut = try BayesianLogisticRegression(fitting: examples)
        let actual = sut.risk(of: features(1_036), migrainesLogged: migraines)

        #expect(actual.certainty == expectedCertainty)
        #expect(actual.level == expectedLevel)
    }

    // One migraine in a week: a fall reads above a rise, and nothing reads high on one migraine.
    @Test func oneMigraineInAWeekCallsNoHourHigh() throws {
        func level(_ hour: Int) -> Double {
            1_013 + 8 * cos(2 * Double.pi * Double(hour) / 84)
        }
        func features(_ hour: Int) -> TrainingExample.Features {
            let now = level(hour)
            return TrainingExample.Features(
                weather: .init(
                    level: now,
                    rateOfChange: now - level(hour - 1),
                    threeHourChange: now - level(hour - 3),
                    sixHourChange: now - level(hour - 6),
                    twelveHourChange: now - level(hour - 12),
                    twentyFourHourChange: now - level(hour - 24)
                ),
                barometer: nil
            )
        }
        let examples = (0 ..< 170).map { (hour: Int) -> TrainingExample in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(hour), label: hour >= 18 && hour < 42)
        }

        let sut = try BayesianLogisticRegression(fitting: examples)
        let every = (1_000 ..< 1_084).map { sut.risk(of: features($0), migrainesLogged: 1) }

        #expect(every.allSatisfy { $0.level != .high })
        #expect(sut.risk(of: features(1_036), migrainesLogged: 1).probability > sut.risk(of: features(1_064), migrainesLogged: 1).probability)
    }

    // Nothing varies but the weights: 10 of 40 hours before a migraine, each at 1, and the 30 others
    // at a half or at 2. The intercept alone is fitted, so its mode is where the weighed slope is 0:
    // halved, the hours without a migraine make the risk higher than it is at 1, and doubled lower.
    @Test func anHourCountsAsMuchAsItsWeight() throws {
        func examples(weighing weight: Double) -> [TrainingExample] {
            (0 ..< 40).map { (hour: Int) -> TrainingExample in
                TrainingExample(
                    hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                    features: .init(
                        weather: .init(
                            level: 1_010,
                            rateOfChange: nil,
                            threeHourChange: nil,
                            sixHourChange: nil,
                            twelveHourChange: nil,
                            twentyFourHourChange: nil
                        ),
                        barometer: nil
                    ),
                    label: hour < 10,
                    weight: hour < 10 ? 1 : weight
                )
            }
        }

        let intercepts = try [0.5, 1, 2].map { (weight: Double) -> Double in
            let intercept = try BayesianLogisticRegression(fitting: examples(weighing: weight)).weights[0]
            let risk = 1 / (1 + exp(-intercept))
            let slope = (10 * (1 - risk) - weight * 30 * risk) / 24 - intercept / 100
            #expect(abs(slope) < 1e-6)
            return intercept
        }

        #expect(intercepts[0] > intercepts[1])
        #expect(intercepts[1] > intercepts[2])
    }

    // No seed and no randomness: the same examples give the same model, and a different one a
    // different model.
    @Test func theSameExamplesGiveTheSameModel() throws {
        func examples(shift: Int) -> [TrainingExample] {
            (0 ..< 240).map { hour in
                let change = -Double((hour + shift) % 6)
                return TrainingExample(
                    hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                    features: .init(
                        weather: .init(
                            level: 1_000 + Double(hour % 9),
                            rateOfChange: change / 2,
                            threeHourChange: change,
                            sixHourChange: change,
                            twelveHourChange: nil,
                            twentyFourHourChange: nil
                        ),
                        barometer: nil
                    ),
                    label: hour % 6 == 5
                )
            }
        }

        let sut = try BayesianLogisticRegression(fitting: examples(shift: 0))
        let again = try BayesianLogisticRegression(fitting: examples(shift: 0))
        let other = try BayesianLogisticRegression(fitting: examples(shift: 1))

        #expect(sut == again)
        #expect(sut != other)
    }

    // The bits of the usual chance and the first and last weight, fitted to two days of hours, one
    // in two before a migraine after a fall. They pin the scaling, Newton's steps, the factor and
    // fdlibm's exponential and logarithm to the same bits on the Mac and in the watch simulator,
    // which run this same test (WATCH_SIMULATOR_TESTS).
    @Test func theModelIsTheSameBitsOnEveryPlatform() throws {
        let examples = (0 ..< 48).map { (hour: Int) -> TrainingExample in
            let before = hour % 2 == 1
            let change = before ? -Double(hour % 7) - 1.5 : Double(hour % 3) * 0.5
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_005 + change,
                        rateOfChange: change / 3,
                        threeHourChange: change,
                        sixHourChange: change * 1.5,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: hour % 3 == 0 ? nil : .init(
                        level: 990 + change,
                        rateOfChange: nil,
                        threeHourChange: change,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    forecast: .init(pressure: .init(sixHourChange: -change, twelveHourChange: nil, twentyFourHourChange: change * 2))
                ),
                label: before
            )
        }
        let expected: [UInt64] = [4_602_634_610_020_416_228, 13_808_605_767_501_971_282, 4_578_258_076_674_817_244]

        let sut = try BayesianLogisticRegression(fitting: examples)
        let actual = [sut.usualProbability, sut.weights.first ?? 0, sut.weights.last ?? 0].map(\.bitPattern)

        #expect(actual == expected)
    }
}
