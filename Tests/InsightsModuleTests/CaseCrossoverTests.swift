// The matching of each episode with its controls, read in the person's calendar. Each test is
// self-contained.

import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: the matched controls")
struct CaseCrossoverTests {
    // In New York, daylight saving time began on 8 March 2026. An episode at 9:30 on 10 March (13:30
    // UTC) is matched with 9:30 on each weekday a week apart: 14:30 UTC before the change, 13:30
    // after it, not 168 hours back. The control a week before is the one exposed, at 14:00 UTC; the
    // hour 168 hours back, 13:00 UTC on 3 March, isn't.
    @Test func controlsKeepTheClocksHourAcrossDaylightSavingTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let formatter = ISO8601DateFormatter()
        let start = try #require(formatter.date(from: "2026-03-10T13:30:00Z"))
        let hours = [
            ("2026-03-10T13:00:00Z", -8.0),
            ("2026-02-10T14:00:00Z", -1.0),
            ("2026-02-17T14:00:00Z", -1.0),
            ("2026-02-24T14:00:00Z", -1.0),
            ("2026-03-03T14:00:00Z", -7.0),
            ("2026-03-03T13:00:00Z", -1.0),
            ("2026-03-17T13:00:00Z", -1.0),
            ("2026-03-24T13:00:00Z", -1.0),
            ("2026-03-31T13:00:00Z", -1.0),
            ("2026-04-07T13:00:00Z", -1.0)
        ]
        let examples = try hours.map { hour, change in
            TrainingExample(
                hour: try #require(formatter.date(from: hour)),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected = [MatchedSet(caseExposed: true, controls: 8, exposedControls: 1)]

        let actual = CaseCrossover(examples: examples, starts: [start], calendar: calendar).sets(for: .weatherPressureFellOverDay)

        #expect(actual == expected)
    }

    // The same change seen from before it: an episode at 9:30 on 3 March (14:30 UTC) is matched with
    // 9:30 a week on, 13:30 UTC after the change, not 168 hours on. The control a week after is the
    // one exposed, at 13:00 UTC on 10 March; the hour 168 hours on, 14:00 UTC, isn't.
    @Test func controlsAfterAnEpisodeKeepTheClocksHourAcrossDaylightSavingTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let formatter = ISO8601DateFormatter()
        let start = try #require(formatter.date(from: "2026-03-03T14:30:00Z"))
        let hours = [
            ("2026-03-03T14:00:00Z", -8.0),
            ("2026-02-03T14:00:00Z", -1.0),
            ("2026-02-10T14:00:00Z", -1.0),
            ("2026-02-17T14:00:00Z", -1.0),
            ("2026-02-24T14:00:00Z", -1.0),
            ("2026-03-10T13:00:00Z", -7.0),
            ("2026-03-10T14:00:00Z", -1.0),
            ("2026-03-17T13:00:00Z", -1.0),
            ("2026-03-24T13:00:00Z", -1.0),
            ("2026-03-31T13:00:00Z", -1.0)
        ]
        let examples = try hours.map { hour, change in
            TrainingExample(
                hour: try #require(formatter.date(from: hour)),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected = [MatchedSet(caseExposed: true, controls: 8, exposedControls: 1)]

        let actual = CaseCrossover(examples: examples, starts: [start], calendar: calendar).sets(for: .weatherPressureFellOverDay)

        #expect(actual == expected)
    }

    // An episode with no example at its hour has no set, whatever its controls hold, and the design
    // can't use it.
    @Test func anEpisodeWithNoDataHasNoSet() throws {
        let start = Date(timeIntervalSince1970: 1_767_607_200)
        let week: TimeInterval = 7 * 86_400
        let examples = [start.addingTimeInterval(week), start.addingTimeInterval(-week)].map { hour in
            TrainingExample(
                hour: hour,
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -8
                    ),
                    barometer: nil
                ),
                label: false
            )
        }

        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let actual = design.sets(for: .weatherPressureFellOverDay)

        #expect(actual.isEmpty)
        #expect(design.usableEpisodes == 0)
    }

    // An episode with data but no control with any has no set either: it has nothing to be compared
    // with.
    @Test func anEpisodeWithNoControlsHasNoSet() {
        let start = Date(timeIntervalSince1970: 1_767_607_200)
        let examples = [
            TrainingExample(
                hour: start,
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -8
                    ),
                    barometer: nil
                ),
                label: false
            )
        ]

        let actual = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT).sets(for: .weatherPressureFellOverDay)

        #expect(actual.isEmpty)
    }

    // An episode in the last week of the data has no week after it yet, so none of its weeks before
    // is compared with it alone: no pair, no set, and the design can't use it.
    @Test func anEpisodeInTheLastWeekOfDataGetsNoUnpairedEarlierControls() {
        let start = Date(timeIntervalSince1970: 1_767_607_200)
        let week: TimeInterval = 7 * 86_400
        let changes: [(weeks: Double, change: Double)] = [(0, -8), (-4, -1), (-3, -1), (-2, -1), (-1, -1)]
        let examples = changes.map { weeks, change in
            TrainingExample(
                hour: start.addingTimeInterval(weeks * week),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expectedUsable = 0

        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let actual = design.sets(for: .weatherPressureFellOverDay)

        #expect(actual.isEmpty)
        #expect(design.usableEpisodes == expectedUsable)
    }

    // A week after the episode with data pairs with the same week before it alone: one week each way
    // makes two controls, and the three weeks before without a partner are left out.
    @Test func onlyTheWeeksWithDataOnBothSidesAreCompared() {
        let start = Date(timeIntervalSince1970: 1_767_607_200)
        let week: TimeInterval = 7 * 86_400
        let changes: [(weeks: Double, change: Double)] = [(0, -8), (-4, -7), (-3, -7), (-2, -7), (-1, -1), (1, -1)]
        let examples = changes.map { weeks, change in
            TrainingExample(
                hour: start.addingTimeInterval(weeks * week),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected = [MatchedSet(caseExposed: true, controls: 2, exposedControls: 0)]

        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let actual = design.sets(for: .weatherPressureFellOverDay)

        #expect(actual == expected)
        #expect(design.usableEpisodes == 1)
    }

    // The second episode starts two weeks and three hours after the first, so the first's control
    // two weeks on and the second's two weeks back each fall within a day of the other episode: each
    // loses its whole second pair, the week before as well as the week after, and keeps six
    // controls. The fall before the first's control two weeks back goes with its pair.
    @Test func aPairIsDroppedWhenEitherOfItsHoursIsExcluded() {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let second = first.addingTimeInterval(14 * 86_400 + 3 * 3_600)
        let week: TimeInterval = 7 * 86_400
        let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
        func example(at hour: Date, change: Double) -> TrainingExample {
            TrainingExample(
                hour: hour,
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let controls = [first, second].flatMap { start in
            weeks.map { example(at: start.addingTimeInterval($0 * week), change: start == first && $0 == -2 ? -7 : -1) }
        }
        let examples = [example(at: first, change: -8), example(at: second, change: -1)] + controls
        let expected = [
            MatchedSet(caseExposed: true, controls: 6, exposedControls: 0),
            MatchedSet(caseExposed: false, controls: 6, exposedControls: 0)
        ]

        let actual = CaseCrossover(examples: examples, starts: [first, second], calendar: TrainingSet.gregorianInGMT)
            .sets(for: .weatherPressureFellOverDay)

        #expect(actual == expected)
    }

    // A pair counts for an event only when both its hours have an answer for it: the barometer read
    // a week before the episode but not a week after leaves that pair out of the barometer's set,
    // while the weather's keeps it.
    @Test func aPairWithoutAnAnswerOnOneSideIsLeftOutForThatEvent() {
        let start = Date(timeIntervalSince1970: 1_767_607_200)
        let week: TimeInterval = 7 * 86_400
        let weeks: [Double] = [0, -1, 1, -2, 2]
        let examples = weeks.map { weeks in
            TrainingExample(
                hour: start.addingTimeInterval(weeks * week),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: -4, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: weeks == 1 ? nil : TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: weeks == 0 ? -4 : 0, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: nil
                    )
                ),
                label: false
            )
        }
        let expectedBarometer = [MatchedSet(caseExposed: true, controls: 2, exposedControls: 0)]
        let expectedWeather = [MatchedSet(caseExposed: true, controls: 4, exposedControls: 4)]

        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let actualBarometer = design.sets(for: .barometerPressureFellFast)
        let actualWeather = design.sets(for: .weatherPressureFellFast)

        #expect(actualBarometer == expectedBarometer)
        #expect(actualWeather == expectedWeather)
    }
}
