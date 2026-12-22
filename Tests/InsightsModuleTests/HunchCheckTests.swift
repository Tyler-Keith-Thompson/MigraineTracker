// A hunch checked against tiny synthetic histories whose counts are worked out by hand. In GMT. The
// episode starts at 23:20 on a day D, so its whole hour of UTC, H, is 23:00, its window H − 24 to
// H + 8, and the hours within a day of it H − 23 to H + 24. An ordinary day k days before reads the
// window H − 24k − 24 to H − 24k + 8, so day 1, which reaches H − 16, is too near the episode, and the
// hour H − 24k − 12 lies in day k's window alone. A headache logged long before sets when the person
// began logging, so the ordinary days reach back as far as the history does. Each test is
// self-contained.

import Foundation
import Hunches
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: hunch checks", .timeLimit(.minutes(1)))
struct HunchCheckTests {
    // Every hour from H − 1000 to H + 8 at 1013 hPa, but 995 at H − 3, before the episode, and at
    // the one hour of days 5 and 10. Days 2 to 41 have weather at their hour and at 17 hours of
    // their windows or more: 40 ordinary days. Day 42's window holds one hour of weather.
    @Test func aHunchCountsTheEpisodesAndOrdinaryDaysItHeldBefore() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let low: Set<Int> = [-3, -24 * 5 - 12, -24 * 10 - 12]
        let examples = (-1_000 ... 8).map { offset in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(offset) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: low.contains(offset) ? 995 : 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil,
                        twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let entries = [MigraineEntry(start: start), MigraineEntry(start: hour.addingTimeInterval(-2_000 * 3_600), kind: .headache)]
        let hunch = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4)
        ])
        let expectedRate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 2)
        let expectedLastHeld = hour.addingTimeInterval(-3 * 3_600)

        let actual = try HunchCheck(
            hunch: hunch,
            examples: examples,
            entries: entries,
            calendar: TrainingSet.gregorianInGMT,
            now: hour.addingTimeInterval(9 * 3_600)
        )

        #expect(actual.episodes == 1)
        #expect(actual.heldBeforeEpisodes == 1)
        #expect(actual.ordinaryDays == expectedRate)
        #expect(actual.oddsRatio == nil)
        #expect(actual.certainty == .tooEarlyToTell)
        #expect(actual.lastHeld == expectedLastHeld)
        #expect(actual.nextHolds == nil)
    }

    // The window reaches 24 hours before the episode's hour and 8 after, both ends counted.
    @Test(arguments: [(-25, 0), (-24, 1), (0, 1), (8, 1), (9, 0)])
    func theWindowRunsFromADayBeforeTheEpisodesHourToEightHoursAfter(offset: Int, expected: Int) throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = (-30 ... 12).map { index in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: index == offset ? 995 : 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil,
                        twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let hunch = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 995)])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: examples,
            entries: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: hour
        ).heldBeforeEpisodes

        #expect(actual == expected)
    }

    // The weather is under the threshold at H − 3 alone, and every hour but that one holds a
    // temperature under its threshold: the second condition doesn't hold where the first does, so the
    // hunch never holds, though the episode counts.
    @Test func aConditionWithNoValueAtAnHourDoesntHoldThere() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = (-30 ... 8).map { index in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: index == -3 ? 990 : 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil,
                        twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: index == -3
                            ? nil
                            : TrainingExample.ConditionFeatures(
                                level: 30, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                            )
                    )
                ),
                label: false
            )
        }
        let hunch = try Hunch(conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4),
            HunchCondition(series: .temperature, measure: .level, direction: .atOrBelow, threshold: 40)
        ])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: examples,
            entries: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: hour
        )

        #expect(actual.episodes == 1)
        #expect(actual.heldBeforeEpisodes == 0)
        #expect(actual.lastHeld == nil)
    }

    @Test func anEpisodeWithNoneOfTheHunchsSeriesInItsWindowIsntCounted() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = (-30 ... 8).map { index in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 990, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 1_000)])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: examples,
            entries: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: hour
        )

        #expect(actual.episodes == 0)
        #expect(actual.heldBeforeEpisodes == 0)
        #expect(actual.ordinaryDays == nil)
    }

    // The hunch holds three hours before, but the history holds nothing at the episode's own hour.
    @Test func anEpisodeWithoutTheWeatherAtItsHourIsntCounted() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = (-30 ... 8).filter { $0 != 0 }.map { index in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 990, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let hunch = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: examples,
            entries: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: hour
        )

        #expect(actual.episodes == 0)
        #expect(actual.lastHeld == hour.addingTimeInterval(8 * 3_600))
    }

    // The weather at every hour of the window, the temperature at the last `valued` hours of it, from
    // H + 8 back: 17 of its 33 hours answer for both conditions, 16 leave the episode uncounted though
    // the weather covers it all.
    @Test(arguments: [(17, 1), (16, 0)])
    func aWindowAnswersOnlyWhenEveryConditionHasAValueAtHalfItsHours(valued: Int, expected: Int) throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = (-30 ... 8).map { index in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 990, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: index > 8 - valued
                            ? TrainingExample.ConditionFeatures(
                                level: 30, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                            )
                            : nil
                    )
                ),
                label: false
            )
        }
        let hunch = try Hunch(conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000),
            HunchCondition(series: .temperature, measure: .level, direction: .atOrBelow, threshold: 40)
        ])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: examples,
            entries: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: hour
        )

        #expect(actual.episodes == expected)
        #expect(actual.heldBeforeEpisodes == expected)
    }

    @Test func onlyEpisodesOfTheHunchsKindsCount() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = (-30 ... 8).map { index in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 990, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let headaches = try Hunch(kinds: .only(PainKind.headache.category), conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
        ])
        let every = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)])
        let entries = [MigraineEntry(start: start)]

        let actualHeadaches = try HunchCheck(hunch: headaches, examples: examples, entries: entries, calendar: TrainingSet.gregorianInGMT, now: hour)
        let actualEvery = try HunchCheck(hunch: every, examples: examples, entries: entries, calendar: TrainingSet.gregorianInGMT, now: hour)

        #expect(actualHeadaches.episodes == 0)
        #expect(actualEvery.episodes == 1)
    }

    // The owner's hunch: the weather's pressure at 29.6 inHg or under, the temperature down 20 °F
    // over a day and the humidity up over 6 hours, all at H − 2 alone; at H − 4 two of the three.
    @Test func everyConditionMustHoldAtTheSameHour() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        func example(_ index: Int) -> TrainingExample {
            let all = index == -2
            let twoOfThree = index == -4
            return TrainingExample(
                hour: hour.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: all || twoOfThree ? 1_002 : 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil,
                        twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            level: 5, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                            twentyFourHourChange: all || twoOfThree ? -11.5 : -1
                        ),
                        relativeHumidity: TrainingExample.ConditionFeatures(
                            level: 80, threeHourChange: nil, sixHourChange: all ? 25 : 3, twelveHourChange: nil, twentyFourHourChange: nil
                        )
                    )
                ),
                label: false
            )
        }
        let hunch = try Hunch(conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4),
            HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11.1),
            HunchCondition(series: .relativeHumidity, measure: .sixHourChange, direction: .atOrAbove, threshold: 20)
        ])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: (-30 ... 8).map(example),
            entries: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: hour
        )

        #expect(actual.heldBeforeEpisodes == 1)
        #expect(actual.lastHeld == hour.addingTimeInterval(-2 * 3_600))
    }

    // The US AQI 40 until H − 4, 100 from H − 3: a rise of 60 over 3 hours at H − 3 through H − 1,
    // read from the levels as the training set gives no change over 3 hours of the air; its change
    // over a day, which the training set gives, 70 at H − 5 alone.
    @Test func theAirsChangeOverHoursIsReadFromItsLevels() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = (-30 ... 8).map { index in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    airQuality: TrainingExample.AirQualityFeatures(
                        usAirQualityIndex: TrainingExample.AirQualityValueFeatures(
                            level: index < -3 ? 40 : 100,
                            twentyFourHourChange: index == -5 ? 70 : nil
                        )
                    )
                ),
                label: false
            )
        }
        let hunch = try Hunch(conditions: [
            HunchCondition(series: .usAirQualityIndex, measure: .threeHourChange, direction: .atOrAbove, threshold: 60)
        ])
        let overADay = try Hunch(conditions: [
            HunchCondition(series: .usAirQualityIndex, measure: .twentyFourHourChange, direction: .atOrAbove, threshold: 60)
        ])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: examples,
            entries: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: hour
        )
        let actualOverADay = try HunchCheck(
            hunch: overADay,
            examples: examples,
            entries: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: hour
        )

        #expect(actual.heldBeforeEpisodes == 1)
        #expect(actual.lastHeld == hour.addingTimeInterval(-1 * 3_600))
        #expect(actualOverADay.lastHeld == hour.addingTimeInterval(-5 * 3_600))
    }

    // The forecast's hours from the one holding now, H + 2: H + 1 is before it and passed over, though
    // the hunch holds there; it holds at H + 2 itself, the first, and again at H + 5.
    @Test func theNextHourTheForecastHoldsItIsTheFirstFromNowsHour() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        func forecastHour(_ index: Int, level: Double) -> TrainingSet.ForecastHour {
            TrainingSet.ForecastHour(
                hour: hour.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: level, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                )
            )
        }
        let forecast = [
            forecastHour(9, level: 990), forecastHour(1, level: 990), forecastHour(3, level: 1_013),
            forecastHour(5, level: 995), forecastHour(2, level: 999)
        ]
        let hunch = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)])
        let expected = hour.addingTimeInterval(2 * 3_600)

        let actual = try HunchCheck(
            hunch: hunch,
            examples: [],
            forecastHours: forecast,
            entries: [],
            calendar: TrainingSet.gregorianInGMT,
            now: hour.addingTimeInterval(2 * 3_600 + 1_800)
        )

        #expect(actual.nextHolds == expected)
        #expect(actual.episodes == 0)
        #expect(actual.lastHeld == nil)
    }

    @Test func anEmptyHistoryCountsNothing() throws {
        let hunch = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: [],
            entries: [],
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_767_654_000)
        )

        #expect(actual.episodes == 0)
        #expect(actual.heldBeforeEpisodes == 0)
        #expect(actual.ordinaryDays == nil)
        #expect(actual.oddsRatio == nil)
        #expect(actual.certainty == .tooEarlyToTell)
        #expect(actual.lastHeld == nil)
        #expect(actual.nextHolds == nil)
    }

    // Five or four episodes ten weeks apart, each with the pressure low three hours before and never
    // at the hours one to four weeks either side: from five matched sets the case-crossover answers.
    @Test(arguments: [5, 4])
    func fromFiveEpisodesWithControlsTheCaseCrossoverSaysHowSure(count: Int) throws {
        let week = 7 * 24
        let first = Date(timeIntervalSince1970: 1_767_654_000)
        let episodeHours = (0 ..< count).map { $0 * 10 * week + 5 * week }
        let low = Set(episodeHours.map { $0 - 3 })
        let lastHour = (count - 1) * 10 * week + 5 * week + 5 * week
        let examples = (0 ... lastHour).map { index in
            TrainingExample(
                hour: first.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: low.contains(index) ? 990 : 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil,
                        twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let entries = episodeHours.map { MigraineEntry(start: first.addingTimeInterval(Double($0) * 3_600 + 1_200)) }
            + [MigraineEntry(start: first, kind: .headache)]
        let hunch = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
        ])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: examples,
            entries: entries,
            calendar: TrainingSet.gregorianInGMT,
            now: first.addingTimeInterval(Double(examples.count) * 3_600)
        )

        #expect(actual.episodes == count)
        #expect(actual.heldBeforeEpisodes == count)
        if count < Insights.episodesNeeded {
            #expect(actual.oddsRatio == nil)
            #expect(actual.certainty == .tooEarlyToTell)
        } else {
            let oddsRatio = try #require(actual.oddsRatio)
            #expect(actual.certainty == Certainty(episodes: count, oddsRatio: oddsRatio))
            #expect(oddsRatio.pValue < 0.01)
        }
    }

    // History from H − 200 gives days 2 to 8 weather at their hour and at 17 hours of their windows
    // or more (day 8's window, H − 216 to H − 184, exactly 17), a week of them; from H − 199, day 8's
    // window holds 16, and from H − 176 days 2 to 7 answer: too few to say how often.
    @Test(arguments: [(-200, 7), (-199, nil), (-176, nil)] as [(Int, Int?)])
    func ordinaryDaysAreReadFromAWeekOfThem(firstOffset: Int, expected: Int?) throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = (firstOffset ... 8).map { offset in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(offset) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let entries = [MigraineEntry(start: start), MigraineEntry(start: hour.addingTimeInterval(-2_000 * 3_600), kind: .headache)]
        let hunch = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
        ])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: examples,
            entries: entries,
            calendar: TrainingSet.gregorianInGMT,
            now: hour
        ).ordinaryDays?.ordinaryDays

        #expect(actual == expected)
    }

    // Five episodes ten weeks apart with the weather at every hour, the barometer recorded only
    // around each episode (30 hours before to 10 after, low three hours before it) and, every day, at
    // the three hours from 12 hours before the episodes' clock hour, as when Home is opened briefly.
    // A control's or an ordinary day's window holds those three barometer hours alone, which never
    // hold: compared, they would read as the hunch holding before every episode and never otherwise.
    // Under 17 hours of a window they don't answer, so no matched set and no ordinary day is read.
    @Test func aBarometerHunchRecordedOnlyAroundEpisodesComparesNothing() throws {
        let week = 7 * 24
        let first = Date(timeIntervalSince1970: 1_767_654_000)
        let episodeHours = (0 ..< 5).map { $0 * 10 * week + 5 * week }
        let lastHour = 4 * 10 * week + 5 * week + 5 * week
        func barometer(_ index: Int) -> TrainingExample.SeriesFeatures? {
            let nearEpisode = episodeHours.contains { (-30 ... 10).contains(index - $0) }
            let clockHour = ((index - episodeHours[0]) % 24 + 24) % 24
            let opened = (12 ... 14).contains(clockHour)
            guard nearEpisode || opened else { return nil }
            let low = episodeHours.contains { $0 - 3 == index }
            return TrainingExample.SeriesFeatures(
                level: low ? 990 : 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil,
                twelveHourChange: nil, twentyFourHourChange: nil
            )
        }
        let examples = (0 ... lastHour).map { index in
            TrainingExample(
                hour: first.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: barometer(index)
                ),
                label: false
            )
        }
        let entries = episodeHours.map { MigraineEntry(start: first.addingTimeInterval(Double($0) * 3_600 + 1_200)) }
            + [MigraineEntry(start: first, kind: .headache)]
        let hunch = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
            HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 1_000)
        ])

        let actual = try HunchCheck(
            hunch: hunch,
            examples: examples,
            entries: entries,
            calendar: TrainingSet.gregorianInGMT,
            now: first.addingTimeInterval(Double(examples.count) * 3_600)
        )

        #expect(actual.episodes == 5)
        #expect(actual.heldBeforeEpisodes == 5)
        #expect(actual.oddsRatio == nil)
        #expect(actual.certainty == .tooEarlyToTell)
        #expect(actual.ordinaryDays == nil)
    }

    @Test func aCancelledCheckThrowsCancellationError() async throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let examples = (-30 ... 8).map { index in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 990, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let hunch = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)])

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try HunchCheck(
                hunch: hunch,
                examples: examples,
                entries: [MigraineEntry(start: hour.addingTimeInterval(1_200))],
                calendar: TrainingSet.gregorianInGMT,
                now: hour
            )
        }

        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }
}
