// One episode's card against the person's ordinary days at the same clock hour, over tiny synthetic
// histories counted by hand. In GMT. Episodes start at 22:20 on Dec 19, so their whole hour of UTC,
// H, is 499,366 (22:00), and the same clock hour k days before is H − 24k. Each test is
// self-contained.

import Foundation
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: the card of one episode's weather", .timeLimit(.minutes(1)))
struct WeatherAroundEpisodeTests {
    // The pressure's 12-hour change is 0 at every hour but a rise of `rise` hPa to H + 3 and a fall
    // of 4 to H + 5, and no ordinary day's moved: the card's change is the larger of the two either
    // way, the earlier on a tie, rated against the ordinary days' largest change the same way over
    // the same 9 hours (of the 20 days before, the one before reaches within a day of the episode).
    @Test(arguments: [(2.0, -4.0, 0), (5, 5, 0), (4, 4, 0)])
    func theCardsChangeIsTheLargestThroughEightHoursAfter(rise: Double, expectedChange: Double, expectedExposed: Int) throws {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = ((hour - 20 * 24) ... (hour + 30)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil,
                        twelveHourChange: candidate == hour + 3 ? rise : candidate == hour + 5 ? -4 : 0, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expected = QuantityChange(
            quantity: .pressure, change: expectedChange, rate: BaseRate(ordinaryDays: 19, exposedOrdinaryDays: expectedExposed)
        )

        let actual = try #require(HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).weather(at: start))

        #expect(actual.around == [expected])
    }

    // A change 9 hours after the logged hour is past the window: a fall of 6 hPa to H + 9 leaves the
    // card's change at the fall of 1 to H.
    @Test func aChangeNineHoursAfterIsLeftOffTheCard() throws {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = (hour ... (hour + 12)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil,
                        twelveHourChange: candidate == hour + 9 ? -6 : candidate == hour ? -1 : 0, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expected: Double = -1

        let actual = try #require(HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).weather(at: start))

        #expect(actual.around.map(\.change) == [expected])
    }

    // The history ends 3 hours after the logged hour, short of the 8 the window reads: the card's
    // change is the largest of what there is, and the low reads it too.
    @Test func theCardReadsWhatOfTheWindowTheHistoryHolds() throws {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = (hour ... (hour + 3)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016 - Double(candidate - hour), rateOfChange: nil, threeHourChange: nil, sixHourChange: nil,
                        twelveHourChange: -1 - Double(candidate - hour), twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expected: Double = -4

        let actual = try #require(HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).weather(at: start))

        #expect(actual.around.map(\.change) == [expected])
        #expect(actual.low?.hoursToLow == 3)
    }

    // Another episode at 22:20 on Dec 17 puts H − 71 through H − 24 within a day of it, so of the ten
    // days before, the windows of three (from H − 24, H − 48 and H − 72) reach it and seven are
    // ordinary: the card's rate for the pressure's fall over 12 hours counts seven.
    @Test func ordinaryDaysLeaveOutTheHoursNearAnotherEpisode() throws {
        let hour = 499_366
        let starts = [hour, hour - 48].map { Date(timeIntervalSince1970: Double($0) * 3_600 + 1_200) }
        let examples = ((hour - 10 * 24) ... hour).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016,
                        rateOfChange: nil,
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: candidate == hour ? -3 : 0,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let expected = BaseRate(ordinaryDays: 7, exposedOrdinaryDays: 0)

        let matching = HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let weather = try #require(matching.weather(at: starts[0]))
        let actual = weather.around.first { $0.quantity == .pressure }?.rate

        #expect(actual == expected)
    }
}
