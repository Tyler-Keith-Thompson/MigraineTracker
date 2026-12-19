import CalendarService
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
        ), set: .pressure)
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
        ), set: .pressure)
        let expectedMeans: [Double] = [1_005, 0, -4, 0, 0, 0, 990, 0, 0, 0, 0, 0]
        // A feature only one example has, or none, doesn't vary, and is divided by 1.
        let expectedDeviations: [Double] = [5, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
        // The weather's level and last-hour change vary; of the indicators, only those of the
        // features one example has and the other doesn't: the three-hour change and the barometer's
        // level.
        let expectedVaries = [true, true] + [Bool](repeating: false, count: 10)
            + [false, false, true, false, false, false, true, false, false, false, false, false]
        let expectedFirstRow: [Double] = [-1, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
            + [0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0]
        let expectedSecondRow: [Double] = [1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
            + [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

        let sut = StandardScaler(fitting: [first, second], count: FeatureSet.pressure.count)
        let actualRows = [sut.row(first), sut.row(second)]

        #expect(sut.means == expectedMeans)
        #expect(sut.deviations == expectedDeviations)
        #expect(sut.varies == expectedVaries)
        #expect(actualRows == [expectedFirstRow, expectedSecondRow])
    }

    @Test func aScalerOfNoExamplesLeavesEveryFeatureAsItIsAndNoneVaries() {
        let expectedMeans = [Double](repeating: 0, count: 112)
        let expectedDeviations = [Double](repeating: 1, count: 112)
        let expectedVaries = [Bool](repeating: false, count: 224)

        let sut = StandardScaler(fitting: [], count: FeatureSet.pressureAndConditions.count)

        #expect(sut.means == expectedMeans)
        #expect(sut.deviations == expectedDeviations)
        #expect(sut.varies == expectedVaries)
    }

    // Seven readings of 980.1 hPa sum to a mean of 980.1000000000001 and a deviation of about 1e-13,
    // the rounding alone: taken as no spread, so 980.2 scales to 0 rather than a trillion.
    @Test func aFeatureThatVariesByRoundingAloneDoesNotVaryAndScalesToZero() {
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
            ), set: .pressure)
        }
        let expectedDeviation = 1.0
        let expectedScaled = 0.0

        let sut = StandardScaler(fitting: Array(repeating: weather(at: 980.1), count: 7), count: FeatureSet.pressure.count)
        let actual = sut.row(weather(at: 980.2))[0]

        #expect(sut.deviations[0] == expectedDeviation)
        #expect(!sut.varies[0])
        #expect(actual == expectedScaled)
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
            ), set: .pressure)
        }
        let expectedLevelDeviation = 1.0
        let expectedRateDeviation = 1.0
        let expectedThreeHourDeviation = 5e-9

        let sut = StandardScaler(fitting: [
            weather(at: 1_000, changing: 0, threeHours: 0),
            weather(at: 1_000.000_000_02, changing: 1e-10, threeHours: 1e-8)
        ], count: FeatureSet.pressure.count)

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
            ), set: .pressure)
        }
        let expectedLow = -5.0
        let expectedHigh = 5.0
        let expectedWithin = 2.0

        let sut = StandardScaler(fitting: [barometer(at: 1_000), barometer(at: 1_000.4)], count: FeatureSet.pressure.count)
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
        var weights = [Double](repeating: 0, count: 24)
        weights[2] = -1
        let sut = LogisticRegression(
            featureSet: .pressure,
            scaler: StandardScaler(
                means: Array(repeating: 0, count: 12),
                deviations: Array(repeating: 1, count: 12),
                varies: Array(repeating: true, count: 24)
            ),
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

    // A weight of ln 3 on the barometer level's indicator, the 7th of 12: missing, it scores ln 3 and
    // gives three quarters; present at its mean, it scores 0 and gives a half.
    @Test func aMissingBarometerCountsThroughItsIndicatorAndIsNeverGuessed() {
        var weights = [Double](repeating: 0, count: 24)
        weights[18] = log(3)
        weights[6] = 1
        let sut = LogisticRegression(
            featureSet: .pressure,
            scaler: StandardScaler(
                means: [Double](repeating: 0, count: 6) + [1_000, 0, 0, 0, 0, 0],
                deviations: Array(repeating: 1, count: 12),
                varies: Array(repeating: true, count: 24)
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
            try LogisticRegression(fitting: examples, featureSet: .pressure)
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
            try LogisticRegression(fitting: examples, featureSet: .pressure)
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
            try LogisticRegression(fitting: examples, featureSet: .pressure)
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
            try LogisticRegression(fitting: examples, featureSet: .pressure)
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
            try LogisticRegression(fitting: steadyHours + hoursBefore, featureSet: .pressure)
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

        let sut = try LogisticRegression(fitting: steadyHours + hoursBefore, featureSet: .pressure)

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
            try LogisticRegression(fitting: examples, featureSet: .pressure)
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

        let sut = try LogisticRegression(fitting: examples, featureSet: .pressure)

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

        let sut = try LogisticRegression(fitting: examples, featureSet: .pressure, seed: 7)
        let again = try LogisticRegression(fitting: examples, featureSet: .pressure, seed: 7)
        let otherSeed = try LogisticRegression(fitting: examples, featureSet: .pressure, seed: 8)

        #expect(sut == again)
        #expect(sut != otherSeed)
    }

    // The bits of every weight and the intercept, fitted with seed 52 to two days of hours, one in two
    // before a migraine after a fall, some with the barometer and some of the weather's conditions.
    // They pin the shuffle, the scaling and fdlibm's exponential to the same bits on the Mac and in
    // the watch simulator, which run this same test (WATCH_SIMULATOR_TESTS).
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
                            threeHourChange: change * 0.25,
                            sixHourChange: nil,
                            twelveHourChange: change * -0.5,
                            twentyFourHourChange: hour % 4 == 0 ? nil : change
                        ),
                        relativeHumidity: .init(
                            threeHourChange: -change * 2,
                            sixHourChange: Double(hour % 7) * 5,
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
        // The air's, the context's and Health's columns (each pressure-and-conditions feature's 46th
        // to 112th, and their indicators) never vary here, so their weights stay 0.
        let expectedWeights: [UInt64] = [
            4_579_689_268_044_507_328, 13_821_922_273_397_968_779, 13_821_922_273_397_968_778, 13_819_551_019_547_260_537,
            13_821_922_273_397_968_778, 13_818_009_316_551_296_276, 4_583_758_669_815_440_474, 13_818_427_525_753_067_531,
            13_818_427_525_753_067_531, 0, 13_818_427_525_753_067_531, 0,
            13_819_302_121_935_446_472, 0, 4_595_930_085_080_670_664, 13_814_495_093_961_591_055,
            0, 0, 0, 0,
            0, 0, 0, 0,
            4_598_550_236_543_192_970, 13_815_368_259_470_942_305, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            4_598_993_805_760_249_239, 4_598_993_805_760_249_239, 0, 4_592_691_885_094_079_647,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 4_577_149_527_692_828_088,
            0, 13_814_906_054_412_608_306, 13_782_535_917_897_334_136, 13_782_535_917_897_334_136,
            13_782_535_917_897_334_136, 0, 13_782_535_917_897_334_136, 0,
            13_814_034_275_589_152_504, 0, 13_814_034_275_589_152_504, 13_817_451_286_095_230_941,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            4_577_149_527_692_828_088, 4_577_149_527_692_828_088, 0, 4_577_149_527_692_828_088,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0,
            0, 0, 0, 0
        ]
        let expectedBias: UInt64 = 4_586_262_745_282_699_431

        let sut = try LogisticRegression(fitting: examples, featureSet: .pressureAndConditions, seed: 52)

        #expect(sut.weights.map(\.bitPattern) == expectedWeights)
        #expect(sut.bias.bitPattern == expectedBias)
    }

    // Each condition's four changes sit where the vector's order puts them, after the twelve of the
    // pressure, in degrees Celsius, percent and kilometers an hour as given, and the precipitation's
    // five last; the pressure alone leaves them all out.
    @Test func eachConditionTakesItsOwnColumnsAfterThePressure() {
        func condition(_ base: Double) -> TrainingExample.ConditionFeatures {
            TrainingExample.ConditionFeatures(
                threeHourChange: base,
                sixHourChange: base + 0.25,
                twelveHourChange: base + 0.5,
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
        func four(_ base: Double) -> [Double?] {
            [base, base + 0.25, base + 0.5, nil]
        }
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 11)
        let missing = [Double?](repeating: nil, count: 4)
        let expectedWithConditions: [Double?] = pressure + four(10) + four(20) + missing + four(40) + four(50) + four(60) + four(70)
            + [1, 2, nil, 4, 5] + [Double?](repeating: nil, count: 22 + 19 + 26)
        let expectedPressure = pressure

        let actualWithConditions = FeatureVector(features, set: .pressureAndConditions).values
        let actualPressure = FeatureVector(features, set: .pressure).values

        #expect(actualWithConditions == expectedWithConditions)
        #expect(actualPressure == expectedPressure)
    }

    // Each air quality value's level and change sit where the vector's order puts them, after the
    // conditions' 33, in the order the features name them; the pressure alone leaves them all out.
    @Test func eachAirQualityValueTakesItsOwnTwoColumnsAfterTheConditions() {
        func value(_ base: Double) -> TrainingExample.AirQualityValueFeatures {
            TrainingExample.AirQualityValueFeatures(level: base, twentyFourHourChange: base + 0.5)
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
            airQuality: .init(
                pm25: value(1),
                pm10: value(2),
                ozone: value(3),
                nitrogenDioxide: value(4),
                usAirQualityIndex: value(5),
                alderPollen: nil,
                birchPollen: value(7),
                grassPollen: value(8),
                mugwortPollen: value(9),
                olivePollen: value(10),
                ragweedPollen: TrainingExample.AirQualityValueFeatures(level: 11, twentyFourHourChange: nil)
            )
        )
        func two(_ base: Double) -> [Double?] {
            [base, base + 0.5]
        }
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 11)
        let conditions = [Double?](repeating: nil, count: 33)
        let expectedWithConditions: [Double?] = pressure + conditions + two(1) + two(2) + two(3) + two(4) + two(5) + [nil, nil]
            + two(7) + two(8) + two(9) + two(10) + [11, nil] + [Double?](repeating: nil, count: 19 + 26)
        let expectedPressure = pressure

        let actualWithConditions = FeatureVector(features, set: .pressureAndConditions).values
        let actualPressure = FeatureVector(features, set: .pressure).values

        #expect(actualWithConditions == expectedWithConditions)
        #expect(actualPressure == expectedPressure)
    }

    // The context's nineteen numbers sit after the air's 22 and before Health's 26: the time (a Saturday at 06:00,
    // not a holiday), the daylight (a polar day: no sunrise or sunset), the travel (a shift of 5
    // hours west in a day, 9 east in three, by their size; 600 m down in a day) and the calendar (the
    // day's load, the next day's missing); the pressure alone leaves them all out.
    @Test func theContextTakesTheNineteenColumnsAfterTheAirAndTheShiftsTheirSize() {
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
            time: TrainingExample.TimeFeatures(hourSine: 1, hourCosine: 0, weekdaySine: -0.75, weekdayCosine: 0.5, isWeekend: true, isHoliday: false),
            daylight: TrainingExample.DaylightFeatures(dayLengthInHours: 24, sunrise: nil, sunset: nil, isSunUp: true),
            travel: TrainingExample.TravelFeatures(timeZoneShiftOverDay: -5, timeZoneShiftOverThreeDays: 9, elevationChangeOverDay: -600),
            schedule: TrainingExample.ScheduleFeatures(today: CalendarDayLoad(bookedHours: 3.5, timedEvents: 4, allDayEvents: 1))
        )
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 11)
        let weatherAndAir = [Double?](repeating: nil, count: 33 + 22)
        let expectedWithConditions: [Double?] = pressure + weatherAndAir + [1, 0, -0.75, 0.5, 1, 0] + [24, nil, nil, 1] + [5, 9, -600]
            + [3.5, 4, 1] + [nil, nil, nil] + [Double?](repeating: nil, count: 26)
        let expectedPressure = pressure

        let actualWithConditions = FeatureVector(features, set: .pressureAndConditions).values
        let actualPressure = FeatureVector(features, set: .pressure).values

        #expect(actualWithConditions == expectedWithConditions)
        #expect(actualPressure == expectedPressure)
    }

    // Health's twenty-six numbers sit last, after the context's 19: the hours asleep; the heart rate
    // variability, the resting heart rate, the respiratory rate, the blood oxygen and the wrist
    // temperature, each its level and change; the seven amounts of the day; the flow (1 or 0) and the
    // days since the period started; the mood; and the five symptoms' counts. The pressure alone
    // leaves them all out.
    @Test func healthTakesTheLastTwentySixColumnsInItsOrder() {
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
            health: TrainingExample.HealthFeatures(
                sleepHours: 6.5,
                heartRateVariability: TrainingExample.HealthLevelFeatures(level: 42, twentyFourHourChange: -3),
                restingHeartRate: nil,
                respiratoryRate: TrainingExample.HealthLevelFeatures(level: 14, twentyFourHourChange: nil),
                oxygenSaturation: TrainingExample.HealthLevelFeatures(level: 97, twentyFourHourChange: 1),
                wristTemperature: TrainingExample.HealthLevelFeatures(level: 35.5, twentyFourHourChange: 0.25),
                steps: 8_000,
                exerciseMinutes: 30,
                environmentalAudioExposure: 65,
                daylightMinutes: nil,
                caffeine: 190,
                alcoholicBeverages: 2,
                water: 1_500,
                menstrualFlowToday: false,
                daysSincePeriodStarted: 12.5,
                stateOfMindValence: -0.5,
                nausea: 1,
                dizziness: nil,
                fatigue: 2,
                appetiteChanges: nil,
                moodChanges: 3
            )
        )
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 11)
        let beforeHealth = [Double?](repeating: nil, count: 33 + 22 + 6 + 4)
        let travel: [Double?] = [nil, nil, nil]
        let calendar = [Double?](repeating: nil, count: 6)
        let health: [Double?] = [6.5, 42, -3, nil, nil, 14, nil, 97, 1, 35.5, 0.25]
            + [8_000, 30, 65, nil, 190, 2, 1_500]
            + [0, 12.5, -0.5]
            + [1, nil, 2, nil, 3]
        let expectedWithConditions = pressure + beforeHealth + travel + calendar + health
        let expectedPressure = pressure

        let actualWithConditions = FeatureVector(features, set: .pressureAndConditions).values
        let actualPressure = FeatureVector(features, set: .pressure).values

        #expect(actualWithConditions == expectedWithConditions)
        #expect(actualPressure == expectedPressure)
    }

    // Where the holidays aren't known, the holiday's number is missing and the rest of the time is
    // there.
    @Test func anUnknownHolidayIsMissingAndTheRestOfTheTimeIsThere() {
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
            time: TrainingExample.TimeFeatures(hourSine: 0, hourCosine: 1, weekdaySine: 0, weekdayCosine: 1, isWeekend: false, isHoliday: nil)
        )
        let expected: [Double?] = [0, 1, 0, 1, 0, nil]

        let actual = Array(FeatureVector(features, set: .pressureAndConditions).values[67 ..< 73])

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

        let sut = try LogisticRegression(fitting: examples, featureSet: .pressureAndConditions)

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
        let expected = try LogisticRegression(fitting: examples, featureSet: .pressure)

        let actual = try JSONDecoder().decode(LogisticRegression.self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    // Each breaks one rule and keeps the others, so each pins its own check. The first two have no
    // feature set, as versions before the sets kept: a model of the pressure alone, and one of the
    // conditions' levels too. The last three are models of the conditions from before the air joined
    // them, from before the context did and from before Health did.
    @Test(arguments: [
        [nil, "12", "12", "24", "24"],
        [nil, "52", "52", "104", "104"],
        ["pressureAndBarometer", "12", "12", "24", "24"],
        ["pressure", "11", "12", "24", "24"],
        ["pressure", "12", "11", "24", "24"],
        ["pressure", "12", "12", "23", "24"],
        ["pressure", "12", "12", "24", "23"],
        ["pressure", "12", "12", nil, "24"],
        ["pressureAndConditions", "12", "12", "24", "24"],
        ["pressureAndConditions", "45", "45", "90", "90"],
        ["pressureAndConditions", "67", "67", "134", "134"],
        ["pressureAndConditions", "86", "86", "172", "172"]
    ])
    func aStoredModelOfOtherFeaturesThrowsFeatureCountMismatch(stored: [String?]) throws {
        var model: [String: Any] = ["bias": 0]
        model["featureSet"] = stored[0]
        model["means"] = [Double](repeating: 0, count: Int(stored[1] ?? "") ?? 0)
        model["deviations"] = [Double](repeating: 1, count: Int(stored[2] ?? "") ?? 0)
        model["varies"] = stored[3].map { [Bool](repeating: true, count: Int($0) ?? 0) }
        model["weights"] = [Double](repeating: 0, count: Int(stored[4] ?? "") ?? 0)
        let data = try JSONSerialization.data(withJSONObject: model)

        #expect(throws: LogisticRegression.FeatureCountMismatch()) {
            try JSONDecoder().decode(LogisticRegression.self, from: data)
        }
    }

    @Test func aStoredModelWithADeviationOfZeroDoesNotDecode() throws {
        let model: [String: Any] = [
            "featureSet": "pressure",
            "means": [Double](repeating: 0, count: 12),
            "deviations": [Double](repeating: 1, count: 11) + [0],
            "varies": [Bool](repeating: true, count: 24),
            "weights": [Double](repeating: 0, count: 24),
            "bias": 0
        ]
        let stored = try JSONSerialization.data(withJSONObject: model)

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(LogisticRegression.self, from: stored)
        }
    }

    // JSON can't hold infinity, so these are property lists, which can.
    @Test(arguments: ["means", "weights", "bias"])
    func aStoredModelWithAValueThatIsNotFiniteDoesNotDecode(key: String) throws {
        var model: [String: Any] = [
            "featureSet": "pressure",
            "means": [Double](repeating: 0, count: 12),
            "deviations": [Double](repeating: 1, count: 12),
            "varies": [Bool](repeating: true, count: 24),
            "weights": [Double](repeating: 0, count: 24),
            "bias": 0.0
        ]
        model[key] = key == "bias" ? Double.infinity : [Double](repeating: 0, count: key == "means" ? 11 : 23) + [.infinity]
        let stored = try PropertyListSerialization.data(fromPropertyList: model, format: .binary, options: 0)

        #expect(throws: DecodingError.self) {
            try PropertyListDecoder().decode(LogisticRegression.self, from: stored)
        }
    }

    // A weight of ln 3 on the three-hour change, which only the first of the numbers that vary
    // reaches: a fall of 1 hPa scores -ln 3 and gives a quarter. The rate of change, which didn't
    // vary, counts for nothing though its weight is 5.
    @Test func aStoredModelInAPropertyListDecodes() throws {
        let lnThree: Double = log(3)
        let model: [String: Any] = [
            "featureSet": "pressure",
            "means": [Double](repeating: 0, count: 12),
            "deviations": [Double](repeating: 1, count: 12),
            "varies": [false, false, true] + [Bool](repeating: false, count: 21),
            "weights": [0, 5, lnThree] + [Double](repeating: 0, count: 21),
            "bias": 0.0
        ]
        let stored = try PropertyListSerialization.data(fromPropertyList: model, format: .binary, options: 0)
        let expected = 0.25

        let actual = try PropertyListDecoder().decode(LogisticRegression.self, from: stored).probability(
            of: TrainingExample.Features(
                weather: .init(
                    level: 1_000,
                    rateOfChange: 3,
                    threeHourChange: -1,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil
            )
        )

        #expect(abs(actual - expected) < 1e-12)
    }

    // The temperature and the barometer were missing from every hour the model was fitted to, so
    // their columns and their indicators never varied: an hour with them gives the risk an hour
    // without them does, however far from anything the training saw.
    @Test func featuresTheTrainingNeverSawDoNotMoveThePrediction() throws {
        func hour(change: Double, rain: Double, temperature: TrainingExample.ConditionFeatures?, barometer: Bool) -> TrainingExample.Features {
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
                conditions: .init(
                    temperature: temperature,
                    precipitation: .init(lastHour: rain, threeHourTotal: rain * 3, sixHourTotal: nil, twelveHourTotal: nil, twentyFourHourTotal: nil)
                )
            )
        }
        let examples = (0 ..< 240).map { (index: Int) -> TrainingExample in
            let before = index % 6 == 5
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(index) * 3_600),
                features: hour(change: before ? -5 : Double(index % 3), rain: Double(index % 4) * 0.5, temperature: nil, barometer: false),
                label: before
            )
        }
        let warming = TrainingExample.ConditionFeatures(threeHourChange: 12, sixHourChange: 20, twelveHourChange: nil, twentyFourHourChange: -30)
        let sut = try LogisticRegression(fitting: examples, featureSet: .pressureAndConditions)
        let expected = [
            sut.probability(of: hour(change: -5, rain: 1, temperature: nil, barometer: false)),
            sut.probability(of: hour(change: 1, rain: 0, temperature: nil, barometer: false))
        ]

        let actual = [
            sut.probability(of: hour(change: -5, rain: 1, temperature: warming, barometer: true)),
            sut.probability(of: hour(change: 1, rain: 0, temperature: warming, barometer: true))
        ]

        #expect(actual == expected)
        #expect(expected[0] != expected[1])
    }

    // An indicator that never varied in training stays 0 in every row, so the fit leaves its weight
    // at 0, as it does a feature's that never varied.
    @Test func aNumberThatNeverVariedKeepsAWeightOfZero() throws {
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
        // The rate and the three-hour change vary, and nothing else does.
        let expectedZero = (0 ..< 24).filter { ![1, 2].contains($0) }

        let sut = try LogisticRegression(fitting: examples, featureSet: .pressure)

        let actual = expectedZero.filter { sut.weights[$0] != 0 }
        #expect(actual.isEmpty)
        #expect(sut.weights[1] != 0 && sut.weights[2] != 0)
    }
}
