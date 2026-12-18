import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

// Pressures and changes are whole or half hectopascals, so the means, deviations and scaled values
// below are exact in a double.
@Suite
struct LogisticRegressionTests {
    @Test func theScalerCentersEachFeatureOnTheExamplesThatHaveItAndMarksTheMissingOnes() {
        let first = FeatureVector(TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: -2,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil
        ))
        let second = FeatureVector(TrainingExample.Features(
            weather: .init(level: 1_010, rateOfChange: 2, threeHourChange: -4, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil),
            barometer: .init(
                level: 990,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            )
        ))
        // Neither has a weather condition: its forty features are all missing, scaled to 0.
        let noConditions = [Double](repeating: 0, count: 40)
        let conditionsMissing = [Double](repeating: 1, count: 40)
        let expectedMeans: [Double] = [1_005, 0, -4, 0, 0, 0, 990, 0, 0, 0, 0, 0] + noConditions
        // A feature only one example has, or none, doesn't vary, and is divided by 1.
        let expectedDeviations: [Double] = [5, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1] + conditionsMissing
        let expectedFirstRow: [Double] = [-1, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] + noConditions
            + [0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1] + conditionsMissing
        let expectedSecondRow: [Double] = [1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] + noConditions
            + [0, 0, 0, 1, 1, 1, 0, 1, 1, 1, 1, 1] + conditionsMissing

        let sut = StandardScaler(fitting: [first, second])
        let actualRows = [sut.row(first), sut.row(second)]

        #expect(sut.means == expectedMeans)
        #expect(sut.deviations == expectedDeviations)
        #expect(actualRows == [expectedFirstRow, expectedSecondRow])
    }

    @Test func aScalerOfNoExamplesLeavesEveryFeatureAsItIs() {
        let expectedMeans = [Double](repeating: 0, count: 52)
        let expectedDeviations = [Double](repeating: 1, count: 52)

        let sut = StandardScaler(fitting: [])

        #expect(sut.means == expectedMeans)
        #expect(sut.deviations == expectedDeviations)
    }

    // Seven readings of 980.1 hPa sum to a mean of 980.1000000000001 and a deviation of about 1e-13,
    // the rounding alone: taken as no spread, so 980.2 scales to a tenth rather than a trillion.
    @Test func aFeatureThatVariesByRoundingAloneIsDividedByOne() {
        func weather(at level: Double) -> FeatureVector {
            FeatureVector(TrainingExample.Features(
                weather: .init(
                    level: level,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil
            ))
        }
        let expectedDeviation = 1.0
        let expectedScaled = 0.1

        let sut = StandardScaler(fitting: Array(repeating: weather(at: 980.1), count: 7))
        let actual = sut.row(weather(at: 980.2))[0]

        #expect(sut.deviations[0] == expectedDeviation)
        #expect(abs(actual - expectedScaled) < 1e-9)
    }

    // A deviation below a billionth of the mean, or of 1 for a mean under 1, is no spread: 1000 and
    // 1000.00000002 hPa (a deviation of 1e-8, under 1e-6) and changes of 0 and 1e-10 (a deviation of
    // 5e-11, under 1e-9). A change of 0 and 1e-8 (5e-9) is a spread.
    @Test func aDeviationBelowABillionthOfTheMeanOrOfOneIsNoSpread() {
        func weather(at level: Double, changing rate: Double, threeHours: Double) -> FeatureVector {
            FeatureVector(TrainingExample.Features(
                weather: .init(
                    level: level,
                    rateOfChange: rate,
                    threeHourChange: threeHours,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil
            ))
        }
        let expectedLevelDeviation = 1.0
        let expectedRateDeviation = 1.0
        let expectedThreeHourDeviation = 5e-9

        let sut = StandardScaler(fitting: [
            weather(at: 1_000, changing: 0, threeHours: 0),
            weather(at: 1_000.000_000_02, changing: 1e-10, threeHours: 1e-8)
        ])

        #expect(sut.deviations[0] == expectedLevelDeviation)
        #expect(sut.deviations[1] == expectedRateDeviation)
        #expect(abs(sut.deviations[2] - expectedThreeHourDeviation) < 1e-20)
    }

    // The barometer read 1000 and 1000.4 hPa in training, a deviation of 0.2: 840 hPa, at altitude,
    // would be 801 deviations below and 1002 would be 9 above, and both are held to 5.
    @Test func aScaledNumberIsHeldToFiveDeviationsEitherSide() {
        func barometer(at level: Double) -> FeatureVector {
            FeatureVector(TrainingExample.Features(
                weather: .init(
                    level: 1_013,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: .init(
                    level: level,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                )
            ))
        }
        let expectedLow = -5.0
        let expectedHigh = 5.0
        let expectedWithin = 2.0

        let sut = StandardScaler(fitting: [barometer(at: 1_000), barometer(at: 1_000.4)])
        let actualLow = sut.row(barometer(at: 840))[6]
        let actualHigh = sut.row(barometer(at: 1_002))[6]
        let actualWithin = sut.row(barometer(at: 1_000.6))[6]

        #expect(actualLow == expectedLow)
        #expect(actualHigh == expectedHigh)
        #expect(abs(actualWithin - expectedWithin) < 1e-9)
    }

    // A weight of -1 on the three-hour change, scaled by 1 around 0: a fall of ln 3 hPa scores ln 3,
    // and the logistic function of ln 3 is 1 / (1 + 1/3), three quarters.
    @Test func theProbabilityIsTheLogisticFunctionOfTheWeighedFeatures() {
        var weights = [Double](repeating: 0, count: 104)
        weights[2] = -1
        let sut = LogisticRegression(
            scaler: StandardScaler(means: Array(repeating: 0, count: 52), deviations: Array(repeating: 1, count: 52)),
            weights: weights,
            bias: 0
        )
        let features = TrainingExample.Features(
            weather: .init(level: 0, rateOfChange: 0, threeHourChange: -log(3), sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0),
            barometer: .init(level: 0, rateOfChange: 0, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0)
        )
        let expected = 0.75

        let actual = sut.probability(of: features)

        #expect(abs(actual - expected) < 1e-12)
    }

    // A weight of ln 3 on the barometer level's indicator, the 7th of 52: missing, it scores ln 3 and
    // gives three quarters; present at its mean, it scores 0 and gives a half.
    @Test func aMissingBarometerCountsThroughItsIndicatorAndIsNeverGuessed() {
        var weights = [Double](repeating: 0, count: 104)
        weights[58] = log(3)
        weights[6] = 1
        let sut = LogisticRegression(
            scaler: StandardScaler(
                means: [Double](repeating: 0, count: 6) + [1_000, 0, 0, 0, 0, 0] + [Double](repeating: 0, count: 40),
                deviations: Array(repeating: 1, count: 52)
            ),
            weights: weights,
            bias: 0
        )
        let weather = TrainingExample.SeriesFeatures(
            level: 1_013,
            rateOfChange: nil,
            threeHourChange: nil,
            sixHourChange: nil,
            twelveHourChange: nil,
            twentyFourHourChange: nil
        )
        let barometer = TrainingExample.SeriesFeatures(
            level: 1_000,
            rateOfChange: nil,
            threeHourChange: nil,
            sixHourChange: nil,
            twelveHourChange: nil,
            twentyFourHourChange: nil
        )
        let expectedMissing = 0.75
        let expectedAtTheMean = 0.5

        let actualMissing = sut.probability(of: TrainingExample.Features(weather: weather, barometer: nil))
        let actualAtTheMean = sut.probability(of: TrainingExample.Features(weather: weather, barometer: barometer))

        #expect(abs(actualMissing - expectedMissing) < 1e-12)
        #expect(actualAtTheMean == expectedAtTheMean)
    }

    @Test func theLogisticFunctionIsAHalfAtZeroAndStaysBetweenZeroAndOne() {
        let expected = [0.5, 1, 0]

        let actual = [LogisticRegression.sigmoid(0), LogisticRegression.sigmoid(1_000), LogisticRegression.sigmoid(-1_000)]

        #expect(actual == expected)
    }

    @Test func noExamplesThrowsNoExamples() {
        let examples: [TrainingExample] = []

        #expect(throws: LogisticRegression.TrainingError.noExamples) {
            try LogisticRegression(fitting: examples)
        }
    }

    @Test func oneExampleThrowsOneLabel() {
        func steady(at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(level: level, rateOfChange: 0, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0),
                barometer: nil
            )
        }
        let examples = [TrainingExample(hour: Date(timeIntervalSince1970: 1_797_379_200), features: steady(at: 1_013), label: true)]

        #expect(throws: LogisticRegression.TrainingError.oneLabel) {
            try LogisticRegression(fitting: examples)
        }
    }

    @Test func examplesAllBeforeAMigraineThrowOneLabel() {
        func steady(at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(level: level, rateOfChange: 0, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0),
                barometer: nil
            )
        }
        let examples = (0 ..< 5).map { TrainingExample(
            hour: Date(timeIntervalSince1970: Double($0) * 3_600),
            features: steady(at: 1_013),
            label: true
        ) }

        #expect(throws: LogisticRegression.TrainingError.oneLabel) {
            try LogisticRegression(fitting: examples)
        }
    }

    @Test func examplesNoneBeforeAMigraineThrowOneLabel() {
        func steady(at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(level: level, rateOfChange: 0, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0),
                barometer: nil
            )
        }
        let examples = (0 ..< 5).map { TrainingExample(
            hour: Date(timeIntervalSince1970: Double($0) * 3_600),
            features: steady(at: 1_013),
            label: false
        ) }

        #expect(throws: LogisticRegression.TrainingError.oneLabel) {
            try LogisticRegression(fitting: examples)
        }
    }

    // A day of hours before migraines, after a fall of 6 hPa, against two days of steady ones: one
    // hour short of a day throws, and a whole day fits.
    @Test func fewerThanADayOfHoursBeforeAMigraineThrowTooFewMigraineHours() {
        func steady(at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(level: level, rateOfChange: 0, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0),
                barometer: nil
            )
        }
        func falling(by change: Double, at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: level,
                    rateOfChange: change / 2,
                    threeHourChange: change,
                    sixHourChange: change,
                    twelveHourChange: change,
                    twentyFourHourChange: change
                ),
                barometer: nil
            )
        }
        let steadyHours = (0 ..< 48).map {
            TrainingExample(hour: Date(timeIntervalSince1970: Double($0) * 3_600), features: steady(at: 1_013), label: false)
        }
        let hoursBefore = (48 ..< 71).map {
            TrainingExample(hour: Date(timeIntervalSince1970: Double($0) * 3_600), features: falling(by: -6, at: 1_005), label: true)
        }

        #expect(throws: LogisticRegression.TrainingError.tooFewMigraineHours) {
            try LogisticRegression(fitting: steadyHours + hoursBefore)
        }
    }

    @Test func aDayOfHoursBeforeAMigraineFits() throws {
        func steady(at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(level: level, rateOfChange: 0, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0),
                barometer: nil
            )
        }
        func falling(by change: Double, at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: level,
                    rateOfChange: change / 2,
                    threeHourChange: change,
                    sixHourChange: change,
                    twelveHourChange: change,
                    twentyFourHourChange: change
                ),
                barometer: nil
            )
        }
        let steadyHours = (0 ..< 48).map {
            TrainingExample(hour: Date(timeIntervalSince1970: Double($0) * 3_600), features: steady(at: 1_013), label: false)
        }
        let hoursBefore = (48 ..< 72).map {
            TrainingExample(hour: Date(timeIntervalSince1970: Double($0) * 3_600), features: falling(by: -6, at: 1_005), label: true)
        }

        let sut = try LogisticRegression(fitting: steadyHours + hoursBefore)

        #expect(sut.probability(of: falling(by: -6, at: 1_005)) > sut.probability(of: steady(at: 1_013)))
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func aFeatureThatIsNotFiniteThrowsNotFinite(number: Double) {
        func steady(at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(level: level, rateOfChange: 0, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0),
                barometer: nil
            )
        }
        func falling(at level: Double, barometerChange: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: level,
                    rateOfChange: -3,
                    threeHourChange: -6,
                    sixHourChange: -6,
                    twelveHourChange: -6,
                    twentyFourHourChange: -6
                ),
                barometer: .init(
                    level: 1_000,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: barometerChange
                )
            )
        }
        // The last number of the last example: every check before it passes.
        let examples = (0 ..< 72).map { (hour: Int) -> TrainingExample in
            let barometerChange: Double = hour == 71 ? number : -6
            let features = hour < 48 ? steady(at: 1_013) : falling(at: 1_005, barometerChange: barometerChange)
            return TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features, label: hour >= 48)
        }

        #expect(throws: LogisticRegression.TrainingError.notFinite) {
            try LogisticRegression(fitting: examples)
        }
    }

    // Twelve days of hours, one in twelve after a fall of 5 hPa in three hours and before a migraine,
    // the rest steady: the model learns that a fall comes before a migraine, though they are rare.
    @Test func aModelOfMigrainesAfterFallsGivesAFallAHighRiskAndSteadyPressureALowOne() throws {
        func steady(at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(level: level, rateOfChange: 0, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0),
                barometer: nil
            )
        }
        func falling(by change: Double, at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: level,
                    rateOfChange: change / 2,
                    threeHourChange: change,
                    sixHourChange: change,
                    twelveHourChange: change,
                    twentyFourHourChange: change
                ),
                barometer: nil
            )
        }
        let examples = (0 ..< 288).map { (hour: Int) -> TrainingExample in
            let time = Date(timeIntervalSince1970: Double(hour) * 3_600)
            guard hour % 12 == 0 else {
                return TrainingExample(hour: time, features: steady(at: 1_010 + Double(hour % 7)), label: false)
            }
            return TrainingExample(hour: time, features: falling(by: -5, at: 1_008 + Double(hour % 5)), label: true)
        }

        let sut = try LogisticRegression(fitting: examples)

        #expect(RiskLevel(probability: sut.probability(of: falling(by: -5, at: 1_010))) == .high)
        #expect(RiskLevel(probability: sut.probability(of: steady(at: 1_013))) == .low)
    }

    @Test func theSameExamplesAndSeedGiveTheSameModel() throws {
        func falling(by change: Double, at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: level,
                    rateOfChange: change / 2,
                    threeHourChange: change,
                    sixHourChange: change,
                    twelveHourChange: change,
                    twentyFourHourChange: change
                ),
                barometer: nil
            )
        }
        let examples = (0 ..< 240).map { (hour: Int) -> TrainingExample in
            let change = -Double(hour % 6)
            let level = 1_000 + Double(hour % 9)
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: falling(by: change, at: level),
                label: hour % 6 == 5
            )
        }

        let sut = try LogisticRegression(fitting: examples, seed: 7)
        let again = try LogisticRegression(fitting: examples, seed: 7)
        let otherSeed = try LogisticRegression(fitting: examples, seed: 8)

        #expect(sut == again)
        #expect(sut != otherSeed)
    }

    // The bits of every weight and the intercept, fitted with seed 52 to two days of hours, one in two
    // before a migraine after a fall, some with the barometer and some of the weather's conditions. They pin the shuffle, the scaling and
    // fdlibm's exponential to the same bits on the Mac and in the watch simulator, which run this
    // same test (WATCH_SIMULATOR_TESTS).
    @Test func theModelFittedWithSeed52IsTheSameBitsOnEveryPlatform() throws {
        let examples = (0 ..< 48).map { (hour: Int) -> TrainingExample in
            let before = hour % 2 == 1
            let change = before ? -Double(hour % 7) - 1.5 : Double(hour % 3) * 0.5
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: TrainingExample.Features(
                    weather: .init(
                        level: 1_000 + Double(hour % 11) * 1.25,
                        rateOfChange: change / 3,
                        threeHourChange: change,
                        sixHourChange: hour % 5 == 0 ? nil : change * 1.5,
                        twelveHourChange: change * 2,
                        twentyFourHourChange: hour % 4 == 0 ? nil : change * 2.5
                    ),
                    barometer: hour % 3 == 0 ? nil : .init(
                        level: 990 + Double(hour % 13) * 0.75,
                        rateOfChange: change / 4,
                        threeHourChange: change * 0.75,
                        sixHourChange: nil,
                        twelveHourChange: change * 1.75,
                        twentyFourHourChange: nil
                    ),
                    conditions: .init(
                        temperature: hour % 6 == 0 ? nil : .init(
                            level: 10 + Double(hour % 9) * 0.5,
                            threeHourChange: change * 0.25,
                            sixHourChange: nil,
                            twelveHourChange: change * -0.5,
                            twentyFourHourChange: hour % 4 == 0 ? nil : change
                        ),
                        relativeHumidity: .init(
                            level: 50 + Double(hour % 7) * 5,
                            threeHourChange: -change * 2,
                            sixHourChange: nil,
                            twelveHourChange: nil,
                            twentyFourHourChange: nil
                        ),
                        precipitation: hour % 5 == 0 ? nil : .init(
                            lastHour: before ? 1.25 : 0,
                            threeHourTotal: before ? 2.5 : 0.25,
                            sixHourTotal: nil,
                            twelveHourTotal: Double(hour % 4) * 1.5,
                            twentyFourHourTotal: nil
                        )
                    )
                ),
                label: before
            )
        }
        let expectedWeights: [UInt64] = [
            4_577_586_477_804_461_209, 13_821_999_012_148_704_098, 13_821_999_012_148_704_097, 13_819_682_255_004_512_139,
            13_821_999_012_148_704_097, 13_818_235_497_371_679_118, 4_583_645_559_515_784_927, 13_818_567_673_347_912_131,
            13_818_567_673_347_912_132, 0, 13_818_567_673_347_912_132, 0,
            4_577_865_374_892_938_281, 13_819_484_127_405_953_830, 0, 4_596_112_090_551_178_022,
            13_815_026_572_231_586_801, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 13_814_420_396_873_699_047,
            4_598_626_975_293_928_289, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 4_598_942_381_450_903_638,
            4_598_942_381_450_903_638, 0, 4_592_676_744_310_045_648, 0,
            0, 0, 0, 4_563_623_150_296_999_852,
            0, 13_815_334_407_784_613_921, 13_801_358_754_543_549_694, 13_801_358_754_543_549_694,
            13_801_358_754_543_549_694, 4_577_631_271_945_360_497, 13_801_358_754_543_549_694, 4_577_631_271_945_360_497,
            13_814_321_252_669_516_983, 13_814_321_252_669_516_983, 4_577_631_271_945_360_497, 13_814_321_252_669_516_983,
            13_817_732_152_116_731_079, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497,
            4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497,
            4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 0,
            0, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497,
            4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497,
            4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497,
            4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497,
            4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_577_631_271_945_360_497, 4_563_623_150_296_999_852,
            4_563_623_150_296_999_852, 4_577_631_271_945_360_497, 4_563_623_150_296_999_852, 4_577_631_271_945_360_497
        ]
        let expectedBias: UInt64 = 4_577_637_090_934_982_399

        let sut = try LogisticRegression(fitting: examples, seed: 52)

        #expect(sut.weights.map(\.bitPattern) == expectedWeights)
        #expect(sut.bias.bitPattern == expectedBias)
    }

    // Each condition's five numbers sit where the vector's order puts them, after the twelve of the
    // pressure, in degrees Celsius, percent, kilometers an hour and millimeters as given.
    @Test func eachConditionTakesItsOwnFiveColumnsAfterThePressure() {
        func condition(_ base: Double) -> TrainingExample.ConditionFeatures {
            TrainingExample.ConditionFeatures(
                level: base,
                threeHourChange: base + 0.25,
                sixHourChange: base + 0.5,
                twelveHourChange: base + 0.75,
                twentyFourHourChange: nil
            )
        }
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            conditions: .init(
                temperature: condition(10),
                dewPoint: condition(20),
                apparentTemperature: nil,
                relativeHumidity: condition(40),
                cloudCover: condition(50),
                windSpeed: condition(60),
                windGusts: condition(70),
                precipitation: .init(lastHour: 1, threeHourTotal: 2, sixHourTotal: nil, twelveHourTotal: 4, twentyFourHourTotal: 5)
            )
        )
        func five(_ base: Double) -> [Double?] {
            [base, base + 0.25, base + 0.5, base + 0.75, nil]
        }
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 11)
        let missing = [Double?](repeating: nil, count: 5)
        let expected: [Double?] = pressure + five(10) + five(20) + missing + five(40) + five(50) + five(60) + five(70) + [1, 2, nil, 4, 5]

        let actual = FeatureVector(features).values

        #expect(actual == expected)
    }

    // Steady pressure throughout; migraines follow hours after heavy rain and a fall in temperature,
    // and none follows a dry, steady hour: a model fitted to them gives the wet hours the higher risk
    // and the dry ones a low one, from the conditions alone.
    @Test func aModelOfMigrainesAfterRainLearnsFromTheConditions() throws {
        let pressure = TrainingExample.SeriesFeatures(
            level: 1_013,
            rateOfChange: 0,
            threeHourChange: 0,
            sixHourChange: 0,
            twelveHourChange: 0,
            twentyFourHourChange: 0
        )
        func weather(rain: Double, cooling: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: pressure,
                barometer: nil,
                conditions: .init(
                    temperature: .init(
                        level: 15 - cooling,
                        threeHourChange: -cooling,
                        sixHourChange: -cooling,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    precipitation: .init(
                        lastHour: rain,
                        threeHourTotal: rain * 3,
                        sixHourTotal: rain * 6,
                        twelveHourTotal: nil,
                        twentyFourHourTotal: nil
                    )
                )
            )
        }
        let examples = (0 ..< 288).map { (hour: Int) -> TrainingExample in
            let time = Date(timeIntervalSince1970: Double(hour) * 3_600)
            guard hour % 12 == 0 else {
                return TrainingExample(hour: time, features: weather(rain: Double(hour % 3) * 0.25, cooling: 0), label: false)
            }
            return TrainingExample(hour: time, features: weather(rain: 6 + Double(hour % 5), cooling: 4), label: true)
        }

        let sut = try LogisticRegression(fitting: examples)

        #expect(RiskLevel(probability: sut.probability(of: weather(rain: 8, cooling: 4))) == .high)
        #expect(RiskLevel(probability: sut.probability(of: weather(rain: 0, cooling: 0))) == .low)
    }

    @Test func aStoredModelDecodesToTheSameModel() throws {
        func falling(by change: Double, at level: Double) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: level,
                    rateOfChange: change / 2,
                    threeHourChange: change,
                    sixHourChange: change,
                    twelveHourChange: change,
                    twentyFourHourChange: change
                ),
                barometer: nil
            )
        }
        let examples = (0 ..< 240).map { (hour: Int) -> TrainingExample in
            let change = -Double(hour % 6)
            let level = 1_000 + Double(hour % 9)
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: falling(by: change, at: level),
                label: hour % 6 == 5
            )
        }
        let expected = try LogisticRegression(fitting: examples)

        let actual = try JSONDecoder().decode(LogisticRegression.self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    // Each breaks one rule and keeps the others, so each pins its own check; the first three are
    // a model of the pressure alone, as versions before the weather's conditions kept.
    @Test(arguments: [[12, 12, 24], [51, 52, 104], [52, 51, 104], [52, 52, 103]])
    func aStoredModelOfOtherFeaturesThrowsFeatureCountMismatch(counts: [Int]) throws {
        let stored = try JSONSerialization.data(withJSONObject: [
            "means": [Double](repeating: 0, count: counts[0]),
            "deviations": [Double](repeating: 1, count: counts[1]),
            "weights": [Double](repeating: 0, count: counts[2]),
            "bias": 0
        ])

        #expect(throws: LogisticRegression.FeatureCountMismatch()) {
            try JSONDecoder().decode(LogisticRegression.self, from: stored)
        }
    }

    @Test func aStoredModelWithADeviationOfZeroDoesNotDecode() throws {
        let means = [Double](repeating: 0, count: 52)
        let deviations = [Double](repeating: 1, count: 51) + [0]
        let weights = [Double](repeating: 0, count: 104)
        let stored = try JSONSerialization.data(withJSONObject: ["means": means, "deviations": deviations, "weights": weights, "bias": 0])

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(LogisticRegression.self, from: stored)
        }
    }

    // JSON can't hold infinity, so these are property lists, which can.
    @Test(arguments: ["means", "weights", "bias"])
    func aStoredModelWithAValueThatIsNotFiniteDoesNotDecode(key: String) throws {
        var model: [String: Any] = [
            "means": [Double](repeating: 0, count: 52),
            "deviations": [Double](repeating: 1, count: 52),
            "weights": [Double](repeating: 0, count: 104),
            "bias": 0.0
        ]
        model[key] = key == "bias" ? Double.infinity : [Double](repeating: 0, count: key == "means" ? 51 : 103) + [.infinity]
        let stored = try PropertyListSerialization.data(fromPropertyList: model, format: .binary, options: 0)

        #expect(throws: DecodingError.self) {
            try PropertyListDecoder().decode(LogisticRegression.self, from: stored)
        }
    }

    @Test func aStoredModelInAPropertyListDecodes() throws {
        let model: [String: Any] = [
            "means": [Double](repeating: 0, count: 52),
            "deviations": [Double](repeating: 1, count: 52),
            "weights": [Double](repeating: 0, count: 104),
            "bias": 0.0
        ]
        let stored = try PropertyListSerialization.data(fromPropertyList: model, format: .binary, options: 0)
        let expected = 0.5

        let actual = try PropertyListDecoder().decode(LogisticRegression.self, from: stored).probability(
            of: TrainingExample.Features(
                weather: .init(
                    level: 1_000,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil
            )
        )

        #expect(actual == expected)
    }
}
