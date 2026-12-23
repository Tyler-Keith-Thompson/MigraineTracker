import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import MigrainePrediction

// Predictions two a day at 09:00 and 15:00 GMT from Dec 15, 2026 unless a test says otherwise.
@Suite
struct DayAheadPrecisionTests {
    @Test func exactlyNineInTenOfTwentyOnTenDaysWarns() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let scores = (0 ..< 20).map { index in
            let hour = nine.addingTimeInterval(TimeInterval(index / 2) * 24 * 3_600 + TimeInterval(index % 2) * 6 * 3_600)
            return PredictionScore(hour: hour, isRight: index >= 2)
        }
        let expected = [18, 20, 10]

        let actual = DayAheadPrecision(scores: scores, calendar: calendar)

        #expect([actual.right, actual.predictions, actual.days] == expected)
        #expect(actual.stage == .warning)
    }

    @Test func seventeenRightOfTwentyAsks() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let scores = (0 ..< 20).map { index in
            let hour = nine.addingTimeInterval(TimeInterval(index / 2) * 24 * 3_600 + TimeInterval(index % 2) * 6 * 3_600)
            return PredictionScore(hour: hour, isRight: index >= 3)
        }

        let actual = DayAheadPrecision(scores: scores, calendar: calendar).stage

        #expect(actual == .asking)
    }

    @Test func nineteenPredictionsAllRightAsk() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let scores = (0 ..< 19).map { index in
            PredictionScore(hour: nine.addingTimeInterval(TimeInterval(index / 2) * 24 * 3_600 + TimeInterval(index % 2) * 6 * 3_600), isRight: true)
        }
        let expected = [19, 19, 10]

        let actual = DayAheadPrecision(scores: scores, calendar: calendar)

        #expect([actual.right, actual.predictions, actual.days] == expected)
        #expect(!actual.isEnough)
        #expect(actual.stage == .asking)
    }

    // A prediction every hour of nine days: enough of them, too few days.
    @Test func manyPredictionsOnNineDaysAsk() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let scores = (0 ..< 9 * 24).map { PredictionScore(hour: midnight.addingTimeInterval(TimeInterval($0) * 3_600), isRight: true) }
        let expected = [216, 216, 9]

        let actual = DayAheadPrecision(scores: scores, calendar: calendar)

        #expect([actual.right, actual.predictions, actual.days] == expected)
        #expect(actual.stage == .asking)
    }

    // The newest predictions back to the first that meet both minimums: here the newest 20, on 10
    // days, all right, so the older wrong ones don't count.
    @Test func onlyTheNewestThatMeetBothMinimumsCount() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let scores = (0 ..< 30).map { index in
            let hour = nine.addingTimeInterval(TimeInterval(index / 2) * 24 * 3_600 + TimeInterval(index % 2) * 6 * 3_600)
            return PredictionScore(hour: hour, isRight: index >= 10)
        }
        let expected = [20, 20, 10]

        let actual = DayAheadPrecision(scores: scores, calendar: calendar)

        #expect([actual.right, actual.predictions, actual.days] == expected)
        #expect(actual.stage == .warning)
    }

    // Twenty right, then three wrong: the newest 20 hold the 3 wrong, 85%.
    @Test func newWrongPredictionsFallBackToAsking() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let right = (0 ..< 20).map { index in
            PredictionScore(hour: nine.addingTimeInterval(TimeInterval(index / 2) * 24 * 3_600 + TimeInterval(index % 2) * 6 * 3_600), isRight: true)
        }
        let wrong = (20 ..< 23).map { index in
            PredictionScore(hour: nine.addingTimeInterval(TimeInterval(index / 2) * 24 * 3_600 + TimeInterval(index % 2) * 6 * 3_600), isRight: false)
        }
        let before = DayAheadPrecision(scores: right, calendar: calendar).stage

        let actual = DayAheadPrecision(scores: right + wrong, calendar: calendar).stage

        #expect(before == .warning)
        #expect(actual == .asking)
    }

    @Test func noScoresAsk() {
        let expected = [0, 0, 0]

        let actual = DayAheadPrecision(scores: [], calendar: Calendar(identifier: .gregorian))

        #expect([actual.right, actual.predictions, actual.days] == expected)
        #expect(actual.stage == .asking)
    }

    @Test("The stage is the reference's over the newest predictions that meet both minimums", .tags(.randomized))
    func theStageIsTheReferences() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let wrongRate = generator.uniform(in: 0.0 ..< 0.3)
            let offsets = Set((0 ..< generator.integer(in: 0 ... 60)).map { _ in generator.integer(in: 0 ... 30 * 24) })
            let scores = offsets.map { PredictionScore(
                hour: midnight.addingTimeInterval(TimeInterval($0) * 3_600),
                isRight: !generator.bernoulli(wrongRate)
            ) }
            // Try every count of the newest, shortest first, until one meets both minimums.
            let newest = scores.sorted { $0.hour > $1.hour }
            let counted = (1 ... max(newest.count, 1)).lazy.map { Array(newest.prefix($0)) }.first { prefix in
                prefix.count >= 20 && Set(prefix.map { Int($0.hour.timeIntervalSince(midnight)) / 86_400 }).count >= 10
            }
            let share = counted.map { Double($0.filter(\.isRight).count) / Double($0.count) }
            let expected: NotificationStage = (share ?? 0) >= 0.9 - 1e-12 ? .warning : .asking

            let actual = DayAheadPrecision(scores: scores, calendar: calendar).stage

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
