import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import MigrainePrediction

@Suite
struct DayAheadPredictionsTests {
    // A prediction at 09:00 runs to 09:00 the next day; an entry at 15:00 falls in it.
    @Test func anEntryInTheDayAfterMakesThePredictionRight() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let sut = DayAheadPredictions(hours: [nine])
        let expected = [PredictionScore(hour: nine, isRight: true)]

        let actual = sut.scored(against: [nine.addingTimeInterval(6 * 3_600)], at: nine.addingTimeInterval(2 * 24 * 3_600))

        #expect(actual == expected)
    }

    // A No leaves the window without an entry, so it scores as wrong as any empty window does.
    @Test func aWindowWithNoEntryIsWrong() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let sut = DayAheadPredictions(hours: [nine])
        let expected = [PredictionScore(hour: nine, isRight: false)]

        let actual = sut.scored(against: [], at: nine.addingTimeInterval(24 * 3_600))

        #expect(actual == expected)
    }

    // A Yes to the question asked at 09:20 logs its entry then: it can't make the 09:00 prediction
    // right, nor can an episode already under way in that hour.
    @Test func anEntryInThePredictionsOwnHourIsOutsideItsWindow() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let sut = DayAheadPredictions(hours: [nine])
        let expected = [PredictionScore(hour: nine, isRight: false)]

        let actual = sut.scored(
            against: [nine, nine.addingTimeInterval(20 * 60), nine.addingTimeInterval(3_600 - 1)],
            at: nine.addingTimeInterval(24 * 3_600)
        )

        #expect(actual == expected)
    }

    @Test func anEntryAsThePredictionsHourEndsIsInItsWindow() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let sut = DayAheadPredictions(hours: [nine])
        let expected = [PredictionScore(hour: nine, isRight: true)]

        let actual = sut.scored(against: [nine.addingTimeInterval(3_600)], at: nine.addingTimeInterval(24 * 3_600))

        #expect(actual == expected)
    }

    // The entry a Yes logged at 14:20 makes right the predictions of the hours before 14:00 whose day
    // holds it.
    @Test func anEntryMakesRightTheEarlierHoursPredictionsAlone() {
        let thirteen = Date(timeIntervalSince1970: 1_797_379_200 + 13 * 3_600)
        let fourteen = thirteen.addingTimeInterval(3_600)
        let sut = DayAheadPredictions(hours: [thirteen, fourteen])
        let expected = [PredictionScore(hour: thirteen, isRight: true), PredictionScore(hour: fourteen, isRight: false)]

        let actual = sut.scored(against: [fourteen.addingTimeInterval(20 * 60)], at: fourteen.addingTimeInterval(24 * 3_600))

        #expect(actual == expected)
    }

    @Test func anEntryASecondBeforeTheWindowsEndIsInIt() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let sut = DayAheadPredictions(hours: [nine])
        let expected = [PredictionScore(hour: nine, isRight: true)]

        let actual = sut.scored(against: [nine.addingTimeInterval(24 * 3_600 - 1)], at: nine.addingTimeInterval(2 * 24 * 3_600))

        #expect(actual == expected)
    }

    @Test func anEntryAtTheWindowsEndIsOutsideIt() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let sut = DayAheadPredictions(hours: [nine])
        let expected = [PredictionScore(hour: nine, isRight: false)]

        let actual = sut.scored(against: [nine.addingTimeInterval(24 * 3_600)], at: nine.addingTimeInterval(2 * 24 * 3_600))

        #expect(actual == expected)
    }

    @Test func anEntryBeforeThePredictionIsOutsideIt() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let sut = DayAheadPredictions(hours: [nine])
        let expected = [PredictionScore(hour: nine, isRight: false)]

        let actual = sut.scored(against: [nine.addingTimeInterval(-1)], at: nine.addingTimeInterval(24 * 3_600))

        #expect(actual == expected)
    }

    @Test func aPredictionWhoseWindowHasNotEndedIsNotScored() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let sut = DayAheadPredictions(hours: [nine])

        let actual = sut.scored(against: [nine.addingTimeInterval(3_600)], at: nine.addingTimeInterval(24 * 3_600 - 1))

        #expect(actual.isEmpty)
    }

    @Test func noPredictionsScoreNothing() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)

        let actual = DayAheadPredictions().scored(against: [now], at: now)

        #expect(actual.isEmpty)
    }

    @Test func anHourRecordedTwiceIsKeptOnce() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let expected = [nine]

        let actual = DayAheadPredictions().recording(nine).recording(nine).hours

        #expect(actual == expected)
    }

    @Test func aPredictionMoreThanAYearBeforeTheLatestIsDropped() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let latest = nine.addingTimeInterval(DayAheadPredictions.keptFor + 3_600)
        let expected = [nine.addingTimeInterval(3_600), latest]

        let actual = DayAheadPredictions(hours: [nine, nine.addingTimeInterval(3_600)]).recording(latest).hours

        #expect(actual == expected)
    }

    @Test func theNewestFiveHundredAreKept() {
        let nine = Date(timeIntervalSince1970: 1_797_379_200 + 9 * 3_600)
        let hours = (0 ..< 500).map { nine.addingTimeInterval(TimeInterval($0) * 3_600) }
        let latest = nine.addingTimeInterval(500 * 3_600)
        let expected = Array(hours.dropFirst()) + [latest]

        let actual = DayAheadPredictions(hours: hours).recording(latest).hours

        #expect(actual == expected)
    }

    @Test("Each prediction is right as a linear search of the entries says", .tags(.randomized))
    func scoringIsTheReferences() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let origin = Date(timeIntervalSince1970: 1_797_379_200)
            let hourCount = generator.integer(in: 0 ... 30)
            let hours = (0 ..< hourCount).map { _ in origin.addingTimeInterval(TimeInterval(generator.integer(in: 0 ... 240)) * 3_600) }
            let entryCount = generator.integer(in: 0 ... 10)
            let entries = (0 ..< entryCount).map { _ in origin.addingTimeInterval(TimeInterval(generator.integer(in: 0 ... 300 * 60)) * 60) }
            let now = origin.addingTimeInterval(TimeInterval(generator.integer(in: 0 ... 300)) * 3_600)
            let expected = Array(Set(hours)).sorted().filter { $0.addingTimeInterval(24 * 3_600) <= now }.map { hour in
                PredictionScore(
                    hour: hour,
                    isRight: entries.contains { $0 >= hour.addingTimeInterval(3_600) && $0 < hour.addingTimeInterval(24 * 3_600) }
                )
            }

            let actual = DayAheadPredictions(hours: hours).scored(against: entries, at: now)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
