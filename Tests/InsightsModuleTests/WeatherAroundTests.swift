// The weather around an episode against the person's ordinary days at the same clock hour, over tiny
// synthetic histories counted by hand. In GMT. Most episodes start at 22:20 on Dec 19, so their whole
// hour of UTC, H, is 499,366 (22:00), and the same clock hour k days before is H − 24k; the hours
// within a day of the start run from H − 23 to H + 24. Each test is self-contained.

import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: the weather around the latest episodes", .timeLimit(.minutes(1)))
struct WeatherAroundTests {
    // Every evening of the 20 days before, the temperature drops 6 °C over the 6 hours to 22:00, and
    // so it did before the episode. Against every hour that would be rare (one hour a day); against
    // the same hour it happens on all 20 days, so it isn't shared, and the card's rate says 20 of 20.
    @Test func theEveningsUsualCoolingDoesntStandOut() throws {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = ((hour - 20 * 24) ... (hour + 8)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            threeHourChange: nil,
                            sixHourChange: candidate % 24 == 22 ? -6 : 0,
                            twelveHourChange: nil,
                            twentyFourHourChange: nil
                        )
                    )
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expectedChange = ChangeBefore(quantity: .temperature, hours: 6, change: -6, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 20))

        let actual = try HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT)
            .around([start], checkedExposures: 0)

        #expect(actual.summary.changes.isEmpty)
        #expect(actual.episodes.first?.before == [expectedChange])
    }

    // On 10 days at 22:00 the pressure changed −1, −2, −3, −4, 0, 1, −2.5, −3, −5 and 2 hPa over 3
    // hours. A fall of 3 before the episode: 4 of the 10 fell at least as far. A rise of 2: 1 rose at
    // least as much. A change of 0.3 is steady, with no rate.
    @Test(arguments: [
        (-3.0, BaseRate?.some(BaseRate(ordinaryDays: 10, exposedOrdinaryDays: 4))),
        (2, BaseRate(ordinaryDays: 10, exposedOrdinaryDays: 1)),
        (0.3, nil)
    ])
    func aChangeBeforeIsRatedByOrdinaryDaysThatChangedAtLeastAsMuchTheSameWay(change: Double, expected: BaseRate?) {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let ordinary: [Double] = [-1, -2, -3, -4, 0, 1, -2.5, -3, -5, 2]
        let examples = ([0] + Array(1 ... 10)).map { days in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour - 24 * days) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: days == 0 ? change : ordinary[days - 1],
                        sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)

        let actual = HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).weather(at: start)

        #expect(actual?.before.first { $0.quantity == .pressure && $0.hours == 3 }?.rate == expected)
    }

    // The temperature drops 4 °C over 3 hours at one hour after the logged one: 8 hours after counts
    // as after it, 9 doesn't.
    @Test(arguments: [(8, true), (9, false)])
    func anEventCountsThroughEightHoursAfterTheLoggedHour(hoursAfter: Int, counts: Bool) {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = (hour ... (hour + 10)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            threeHourChange: candidate == hour + hoursAfter ? -4 : 0,
                            sixHourChange: nil,
                            twelveHourChange: nil,
                            twentyFourHourChange: nil
                        )
                    )
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)

        let actual = HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).weather(at: start)

        #expect(actual?.after.contains { $0.event == .temperatureDroppedOverThreeHours && $0.size == -4 } == counts)
    }

    // The pressure falls a hectopascal an hour from 1,016 at the logged hour; a lower one 24 hours
    // after it is its low, one 25 hours after is past what the low reads.
    @Test(arguments: [(24, 990.0), (25, 993)])
    func theLowIsReadOverTheTwentyFourHoursAfter(lowerAt: Int, expectedLow: Double) {
        let hour = 499_366
        let examples = (hour ... (hour + 30)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: candidate == hour + lowerAt ? 990 : 1_016 - Double(min(candidate - hour, 23)),
                        rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [], calendar: TrainingSet.gregorianInGMT)

        let actual = HourMatching(features: design.features, starts: [], calendar: TrainingSet.gregorianInGMT).lowAhead(from: hour)

        #expect(actual?.lowLevel == expectedLow)
        #expect(actual?.isComplete == true)
    }

    // The history reaches only 5 hours past the logged hour: the low says so, and so does the card.
    @Test func anEpisodeTooRecentForTheDayAfterShowsWhatIsKnown() {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = (hour ... (hour + 5)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016 - Double(candidate - hour),
                        rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expected = LowAhead(
            startLevel: 1_016, lowLevel: 1_011, hoursToLow: 5, hoursKnown: 5, roseAfter: false, isLowestOfWeek: true, isBelowTenthPercentile: false
        )

        let actual = HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).weather(at: start)

        #expect(actual?.low == expected)
        #expect(actual?.low?.isComplete == false)
        #expect(actual?.hoursAfterKnown == 5)
    }

    // The pressure bottoms out at 1,000 hPa 10 hours after the logged hour; a lower pressure 84 hours
    // after the low makes it not the lowest of its week, 85 hours after doesn't.
    @Test(arguments: [(84, false), (85, true)])
    func theWeekOfALowRunsEightyFourHoursEitherSide(lowerAfter: Int, lowest: Bool) {
        let hour = 499_366
        let examples = ((hour - 100) ... (hour + 100)).map { candidate in
            let level: Double = candidate == hour + 10 ? 1_000 : candidate == hour + 10 + lowerAfter ? 999 : 1_016
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: level, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [], calendar: TrainingSet.gregorianInGMT)

        let actual = HourMatching(features: design.features, starts: [], calendar: TrainingSet.gregorianInGMT).lowAhead(from: hour)

        #expect(actual?.isLowestOfWeek == lowest)
    }

    // 198 hours of pressures from 1,001 hPa up, the logged hour's 1,300 and the low after it: of 200
    // hours, the nearest-rank tenth percentile is the 20th lowest, 1,020. A low at it is at the
    // person's lows; half a hectopascal above isn't. With 165 hours, 167 in all, under a week, there
    // is no percentile, so no low ever is.
    @Test(arguments: [(198, 1_020.0, true), (198, 1_020.5, false), (165, 1_001, false)])
    func theLowIsTheNearestRankTenthPercentileOfAWeekOrMore(hours: Int, low: Double, below: Bool) {
        let hour = 499_366
        let levels = (0 ..< hours).map { 1_001 + Double($0) }
        let examples = (levels.indices.map { (hour - 1_000 - $0, levels[$0]) } + [(hour, 1_300), (hour + 1, low)]).map { candidate, level in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: level, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [], calendar: TrainingSet.gregorianInGMT)

        let actual = HourMatching(features: design.features, starts: [], calendar: TrainingSet.gregorianInGMT).lowAhead(from: hour)

        #expect(actual?.isBelowTenthPercentile == below)
    }

    // All three together over 6 hours: each at its threshold makes it; any one short rules it out,
    // even while another isn't known; one unknown with the rest in leaves no answer.
    @Test(arguments: [
        ([-1.5, -3, 10], true), ([-1.4, -3, 10], false), ([-1.5, -2.9, 10], false), ([-1.5, -3, 9.9], false),
        ([-1.4, nil, 10], false), ([nil, -3, 10], nil)
    ] as [([Double?], Bool?)])
    func allThreeTogetherNeedEachAndOneShortRulesThemOut(changes: [Double?], expected: Bool?) {
        let pressure = changes[0]
        let temperature = changes[1]
        let humidity = changes[2]
        let features = TrainingExample.Features(
            weather: TrainingExample.SeriesFeatures(
                level: 1_016, rateOfChange: nil, threeHourChange: nil, sixHourChange: pressure, twelveHourChange: nil, twentyFourHourChange: nil
            ),
            barometer: nil,
            conditions: TrainingExample.WeatherConditionsFeatures(
                temperature: TrainingExample.ConditionFeatures(
                    threeHourChange: nil,
                    sixHourChange: temperature,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                relativeHumidity: TrainingExample.ConditionFeatures(
                    threeHourChange: nil,
                    sixHourChange: humidity,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                )
            )
        )

        let actual = HourMatchedEvent.pressureFellAsAirCooledAndDampened.isPresent(in: features, tenthPercentile: nil)

        #expect(actual == expected)
    }

    // Each threshold, at it and just short of it.
    @Test(arguments: [
        (HourMatchedEvent.pressureFellOverTwelveHours, -3.0, true), (.pressureFellOverTwelveHours, -2.9, false),
        (.temperatureDroppedOverThreeHours, -3, true), (.temperatureDroppedOverThreeHours, -2.9, false),
        (.temperatureDroppedOverSixHours, -5, true), (.temperatureDroppedOverSixHours, -4.9, false),
        (.humidityRoseOverThreeHours, 10, true), (.humidityRoseOverThreeHours, 9.9, false),
        (.humidityRoseOverSixHours, 15, true), (.humidityRoseOverSixHours, 14.9, false)
    ])
    func eachEventComesAtItsThreshold(event: HourMatchedEvent, change: Double, expected: Bool) {
        let features = TrainingExample.Features(
            weather: TrainingExample.SeriesFeatures(
                level: 1_016, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: change, twentyFourHourChange: nil
            ),
            barometer: nil,
            conditions: TrainingExample.WeatherConditionsFeatures(
                temperature: TrainingExample.ConditionFeatures(
                    threeHourChange: change,
                    sixHourChange: change,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                relativeHumidity: TrainingExample.ConditionFeatures(
                    threeHourChange: change,
                    sixHourChange: change,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                )
            )
        )

        let actual = event.isPresent(in: features, tenthPercentile: nil)

        #expect(actual == expected)
    }

    // Three episodes on Dec 19, 16 and 13 at 22:20, 20 ordinary days at 22:00 before the first, none
    // with a drop: the temperature drops 4 °C over 3 hours at the hour logged for the first two, so
    // 2 of 3 share it; the humidity rises 12 points over 3 hours at the last's alone, 1 of 3, which
    // isn't most of them. One thing shared names no near miss.
    @Test func aChangeAroundMostOfTheEpisodesIsSharedAndOneAroundFewerIsnt() throws {
        let hour = 499_366
        let episodeHours = [hour, hour - 72, hour - 144]
        let starts = episodeHours.map { Date(timeIntervalSince1970: Double($0) * 3_600 + 1_200) }
        let examples = ((hour - 30 * 24) ... (hour + 8)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            threeHourChange: episodeHours.prefix(2).contains(candidate) ? -4 : 0,
                            sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                        ),
                        relativeHumidity: TrainingExample.ConditionFeatures(
                            threeHourChange: candidate == episodeHours[2] ? 12 : 0,
                            sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                        )
                    )
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let expectedEvents: [HourMatchedEvent] = [.temperatureDroppedOverThreeHours]

        let actual = try HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
            .summary(of: starts, checkedExposures: 5)

        #expect(actual.changes.map(\.event) == expectedEvents)
        #expect(actual.changes.first?.episodes == 2)
        #expect(actual.changes.first?.typicalSize == -4)
        #expect(actual.nearMiss == nil)
        // The five given, then the 3-hour drop and rise and the low, every hour at the person's
        // tenth percentile of one pressure; the rest have no answer.
        #expect(actual.checked == 5 + 3)
    }
}
