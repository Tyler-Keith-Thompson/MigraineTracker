import CalendarService
import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

// Pressures and changes are whole or half hectopascals, so the means, deviations and scaled values
// below are exact in a double.
@Suite
struct StandardScalerTests {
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
        let expectedMeans: [Double] = [1_005, 0, -4, 0, 0, 0, 990, 0, 0, 0, 0, 0] + [Double](repeating: 0, count: 203)
        // A feature only one example has, or none, doesn't vary, and is divided by 1.
        let expectedDeviations: [Double] = [5, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1] + [Double](repeating: 1, count: 203)
        // The weather's level and last-hour change vary; of the indicators, only those of the
        // features one example has and the other doesn't: the three-hour change and the barometer's
        // level.
        let expectedVaries = [true, true] + [Bool](repeating: false, count: 213)
            + [false, false, true, false, false, false, true] + [Bool](repeating: false, count: 208)
        let expectedFirstRow: [Double] = [-1, -1] + [Double](repeating: 0, count: 213)
            + [0, 0, 1, 0, 0, 0, 1] + [Double](repeating: 0, count: 208)
        let expectedSecondRow = [Double](repeating: 0, count: 430).enumerated().map { $0.offset < 2 ? 1.0 : $0.element }

        let sut = StandardScaler(fitting: [first, second])
        let actualRows = [sut.row(first), sut.row(second)]

        #expect(sut.means == expectedMeans)
        #expect(sut.deviations == expectedDeviations)
        #expect(sut.varies == expectedVaries)
        #expect(actualRows == [expectedFirstRow, expectedSecondRow])
    }

    @Test func aScalerOfNoExamplesLeavesEveryFeatureAsItIsAndNoneVaries() {
        let expectedMeans = [Double](repeating: 0, count: 215)
        let expectedDeviations = [Double](repeating: 1, count: 215)
        let expectedVaries = [Bool](repeating: false, count: 430)

        let sut = StandardScaler(fitting: [])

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
            ))
        }
        let expectedDeviation = 1.0
        let expectedScaled = 0.0

        let sut = StandardScaler(fitting: Array(repeating: weather(at: 980.1), count: 7))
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

    // Two hours of three have a log: 2 and 0 headaches the day before. The count keeps its scale, a
    // mean of 0 and a deviation of 1, and that the first hour has none marks nothing, while the
    // sleep, on the same hours, is scaled and marked.
    @Test func whatThePersonLoggedKeepsItsOwnScaleAndItsAbsenceIsNotMarked() {
        func hour(headaches: Int?, sleep: Double?) -> FeatureVector {
            FeatureVector(TrainingExample.Features(
                weather: .init(
                    level: 1_013,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil,
                health: .init(sleepHours: sleep),
                log: headaches.map { .init(kinds: [.headache: .init(lastDay: $0, lastWeek: 0, hoursSinceLatest: 168)]) } ?? .init()
            ))
        }
        let headacheDay = 188 + 6
        let sleep = 96
        let expectedVarying = [sleep, headacheDay, 215 + sleep]

        let sut = StandardScaler(fitting: [hour(headaches: nil, sleep: nil), hour(headaches: 4, sleep: 8), hour(headaches: 0, sleep: 6)])
        let actual = sut.row(hour(headaches: 3, sleep: 7))

        #expect(sut.varies.indices.filter { sut.varies[$0] } == expectedVarying)
        #expect(sut.means[headacheDay] == 0)
        #expect(sut.deviations[headacheDay] == 1)
        #expect(sut.means[sleep] == 7)
        #expect(actual[headacheDay] == 3)
        #expect(actual[sleep] == 0)
    }
}
