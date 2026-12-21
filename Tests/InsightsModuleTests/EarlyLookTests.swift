// The early look at the latest episodes: what came before them that is rare on the person's
// ordinary days, over tiny synthetic histories whose rates are counted by hand. In GMT. Most
// episodes start at 23:20 on a day D, so their whole hour of UTC, H, is 23:00 and the hours within a
// day of them are H − 23 to H + 24, the whole of day D and after: H − k, k hours before, falls on
// day D − k / 24 (rounded down), and the latest ordinary hour, H − 24, is the last of the day before.
// Each test is self-contained.

import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: early looks", .timeLimit(.minutes(1)))
struct EarlyLookTests {
    // 20 ordinary days before the episode, D − 1 to D − 20, every hour of them held: the pressure
    // fell over a day at one hour of 3 of them (D − 1, D − 9 and D − 17), and fell fast at one hour
    // of 1 (D − 1); both came before the episode, the rise didn't. The 23 hours just before it, all
    // after both falls, are within a day of it and don't count. The fast fall is the rarer, so it
    // comes first.
    @Test func rareEventsBeforeTheEpisodeShowWithTheirRatesRarestFirst() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        func example(hoursBefore: Int, day: Double, fast: Double) -> TrainingExample {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: fast, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: day
            )
            return TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(weather: weather, barometer: nil),
                label: false
            )
        }
        let ordinary = (0 ..< 480).map { index in
            example(
                hoursBefore: 24 + index,
                day: index / 24 % 8 == 0 && index % 24 == 5 ? -8 : -1,
                fast: index / 24 == 0 && index % 24 == 7 ? -4 : 0
            )
        }
        let near = (1 ... 23).map { example(hoursBefore: $0, day: -8, fast: -4) }
        let examples = ordinary + near + [example(hoursBefore: 0, day: -8, fast: -4)]
        let expected = EarlyLook(starts: [start], signs: [
            EarlySign(exposure: .weatherPressureFellFast, episodeStarts: [start], baseRate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 1)),
            EarlySign(exposure: .weatherPressureFellOverDay, episodeStarts: [start], baseRate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 3))
        ])

        let actual = try Insights(
            examples: examples,
            episodes: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: start.addingTimeInterval(3_600)
        )

        #expect(actual.earlyLook == expected)
        #expect(actual.earlyLook?.certainty == .tooEarlyToTell)
    }

    // Of 24 ordinary days, the fall over a day came at an hour of 6, exactly a quarter, so it isn't
    // rare; the fast fall at an hour of 5, under, so it is.
    @Test func anEventBeforeAQuarterOfOrdinaryDaysIsNotRare() {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        func example(hoursBefore: Int, day: Double, fast: Double) -> TrainingExample {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: fast, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: day
            )
            return TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(weather: weather, barometer: nil),
                label: false
            )
        }
        let ordinary = (0 ..< 24 * 24).map { index in
            let day = index / 24
            return example(
                hoursBefore: 24 + index,
                day: day % 4 == 0 && index % 24 == 5 ? -8 : -1,
                fast: day % 4 == 1 && day != 1 && index % 24 == 7 ? -4 : 0
            )
        }
        let examples = ordinary + [example(hoursBefore: 0, day: -8, fast: -4)]
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expected = EarlyLook(starts: [start], signs: [
            EarlySign(exposure: .weatherPressureFellFast, episodeStarts: [start], baseRate: BaseRate(ordinaryDays: 24, exposedOrdinaryDays: 5))
        ])

        let actual = OrdinaryHours(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).earlyLook(at: [start])

        #expect(actual == expected)
    }

    // Four rare events came before the episode, each at one hour of some of 20 ordinary days: the
    // humidity's rise on 1, the pressure's fall over a day and the temperature's rise on 2 each, the
    // fast fall on 4. The three rarest show; the two tied keep the order of the events.
    @Test func atMostThreeSignsShowRarestFirstTiesInTheEventsOrder() {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        func example(hoursBefore: Int, day: Double, fast: Double, temperature: Double, humidity: Double) -> TrainingExample {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: fast, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: day
            )
            let conditions = TrainingExample.WeatherConditionsFeatures(
                temperature: TrainingExample.ConditionFeatures(
                    threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: temperature
                ),
                relativeHumidity: TrainingExample.ConditionFeatures(
                    threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: humidity
                )
            )
            return TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(weather: weather, barometer: nil, conditions: conditions),
                label: false
            )
        }
        let ordinary = (0 ..< 480).map { index in
            let day = index / 24
            let marked = index % 24 == 3
            return example(
                hoursBefore: 24 + index,
                day: marked && day < 2 ? -8 : -1,
                fast: marked && (5 ..< 9).contains(day) ? -4 : 0,
                temperature: marked && (10 ..< 12).contains(day) ? 6 : 0,
                humidity: marked && day == 15 ? 25 : 0
            )
        }
        let examples = ordinary + [example(hoursBefore: 0, day: -8, fast: -4, temperature: 6, humidity: 25)]
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expected: [Exposure] = [.humidityRoseOverDay, .weatherPressureFellOverDay, .temperatureRoseOverDay]

        let actual = OrdinaryHours(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).earlyLook(at: [start])

        #expect(actual?.signs.map(\.exposure) == expected)
    }

    // Nothing rare came before the episode: the pressure held as it does every ordinary hour of the
    // 8 days before it. The look still stands, with no signs.
    @Test func anEpisodeWithNothingRareBeforeItHasALookWithNoSigns() {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = ([0] + Array(24 ..< 24 + 8 * 24)).map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expected = EarlyLook(starts: [start], signs: [])

        let actual = OrdinaryHours(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).earlyLook(at: [start])

        #expect(actual == expected)
    }

    // The weather at the episode's hour but none before it: nothing says how rare anything is, so
    // the look stands with no signs, and the weather around it is still read.
    @Test func anEpisodeWithNoHistoryBeforeItHasALookWithNoSigns() throws {
        let start = Date(timeIntervalSince1970: 1_767_607_200 + 1_200)
        let examples = [
            TrainingExample(
                hour: Date(timeIntervalSince1970: 1_767_607_200),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -8
                    ),
                    barometer: nil
                ),
                label: false
            )
        ]

        let actual = try Insights(
            examples: examples,
            episodes: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: start.addingTimeInterval(3_600)
        )

        #expect(actual.earlyLook == EarlyLook(starts: [start], signs: []))
        #expect(actual.weatherAround?.episodes.map(\.start) == [start])
    }

    // No weather at the episode's hour, though ten days of it before: it can't be looked at.
    @Test func anEpisodeWithNoWeatherAtItsHourCantBeLookedAt() {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = (24 ..< 24 + 10 * 24).map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)

        let actual = OrdinaryHours(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).canLook(at: start)

        #expect(!actual)
    }

    // Two episodes two days apart, the weather held at the earlier one's hour alone: the look passes
    // over the later one, which it can't look at, and stands on the earlier.
    @Test func theLookPassesOverAnEpisodeWithNoWeatherAtItsHour() throws {
        let earlier = Date(timeIntervalSince1970: 1_767_607_200 + 1_200)
        let later = earlier.addingTimeInterval(2 * 86_400)
        let examples = [
            TrainingExample(
                hour: Date(timeIntervalSince1970: 1_767_607_200),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -8
                    ),
                    barometer: nil
                ),
                label: false
            )
        ]
        let expected = EarlyLook(starts: [earlier], signs: [])

        let actual = try Insights(
            examples: examples,
            episodes: [MigraineEntry(start: earlier), MigraineEntry(start: later)],
            calendar: TrainingSet.gregorianInGMT,
            now: later.addingTimeInterval(3_600)
        )

        #expect(actual.earlyLook == expected)
    }

    // An event needs a week of ordinary days with an answer to say how rare it is, a day counting
    // with one hour held: with one hour on each of 6 days the fall over a day has no rate, on 7 it
    // has; the episode can be looked at either way.
    @Test(arguments: [(6, false), (7, true)])
    func aRateNeedsAWeekOfOrdinaryDays(days: Int, rated: Bool) {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let examples = ([0] + (0 ..< days).map { 36 + 24 * $0 }).map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: hoursBefore == 0 ? -8 : -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)

        let ordinary = OrdinaryHours(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT)

        let actual = ordinary.baseRates(before: [start])[.weatherPressureFellOverDay] != nil

        #expect(actual == rated)
        #expect(ordinary.canLook(at: start))
    }

    // The 90 days before the episode are 2,160 hours: the hour 2,160 before it counts, the one 2,161
    // before doesn't, though both fall on day D − 90. The pressure fell before the second alone, so
    // that day counts and isn't one the fall came before: 8 days with D − 1 to D − 7, none exposed.
    @Test func ordinaryHoursReachNinetyDaysBack() {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        func example(hoursBefore: Int, day: Double) -> TrainingExample {
            TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: day
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let examples = [example(hoursBefore: 2_161, day: -8), example(hoursBefore: 2_160, day: -1)]
            + (24 ..< 24 + 7 * 24).map { example(hoursBefore: $0, day: -1) }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expected = BaseRate(ordinaryDays: 8, exposedOrdinaryDays: 0)

        let actual = OrdinaryHours(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT)
            .baseRates(before: [start])[.weatherPressureFellOverDay]

        #expect(actual == expected)
    }

    // Another episode three days before this one: the hours within a day of it aren't ordinary
    // either. The history holds the hours 24 to 263 before this one, days D − 1 to D − 10; the 48
    // from 48 to 95 before it, all of D − 2 and D − 3, are within a day of the earlier one, which
    // started 72 hours before it, leaving 8 days. The pressure fell before the hours 47 and 96, a day
    // or more from it, on D − 1 and D − 4, which count, and 60, within a day, which doesn't.
    @Test func hoursWithinADayOfAnyEpisodeAreLeftOut() {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let earlier = start.addingTimeInterval(-72 * 3_600)
        let examples = (24 ..< 264).map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: [47, 60, 96].contains(hoursBefore) ? -8 : -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected = BaseRate(ordinaryDays: 8, exposedOrdinaryDays: 2)
        let design = CaseCrossover(examples: examples, starts: [start, earlier], calendar: TrainingSet.gregorianInGMT)

        let actual = OrdinaryHours(features: design.features, starts: [start, earlier], calendar: TrainingSet.gregorianInGMT)
            .baseRates(before: [start])[.weatherPressureFellOverDay]

        #expect(actual == expected)
    }

    // A day is the person's: the same hours counted in a calendar five hours behind UTC fall on other
    // days. The history holds the hours 24 to 191 before the episode, D − 1 to D − 7 in UTC, and the
    // pressure fell before the hours 26 and 44, 21:00 and 03:00 on D − 1 in UTC: 7 days, 1 exposed.
    // Five hours behind, the hours run from 18:00 on D − 1 back to 19:00 on D − 8, 8 days, and the
    // falls come at 16:00 on D − 1 and 22:00 on D − 2: 2 of 8.
    @Test func ordinaryDaysAreTheCalendarsDays() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        var behind = Calendar(identifier: .gregorian)
        behind.timeZone = try #require(TimeZone(secondsFromGMT: -5 * 3_600))
        let examples = (24 ..< 192).map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: [26, 44].contains(hoursBefore) ? -8 : -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expected = [BaseRate(ordinaryDays: 7, exposedOrdinaryDays: 1), BaseRate(ordinaryDays: 8, exposedOrdinaryDays: 2)]

        let actual = [TrainingSet.gregorianInGMT, behind].map { calendar in
            OrdinaryHours(features: design.features, starts: [start], calendar: calendar).baseRates(before: [start])[.weatherPressureFellOverDay]
        }

        #expect(actual == expected)
    }

    // Four episodes the design can use and a fifth from two days ago: below five, every episode can
    // be looked at, and the latest three are, latest first.
    @Test func belowFiveEveryEpisodeIsLookedAtLatestThreeKept() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let day: TimeInterval = 86_400
        let starts = [40.0, 60, 80, 100, 198].map { first.addingTimeInterval($0 * day + 1_200) }
        let examples = (0 ..< 200 * 24).map { index in
            let hour = first.addingTimeInterval(Double(index) * 3_600)
            let isEpisode = starts.contains { $0.timeIntervalSince(hour) >= 0 && $0.timeIntervalSince(hour) < 3_600 }
            return TrainingExample(
                hour: hour,
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: isEpisode ? -8 : -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let now = first.addingTimeInterval(200 * day)
        let expectedStarts = [starts[4], starts[3], starts[2]]
        let expectedSearch = PatternSearch.needsMoreEpisodes(
            EpisodeCounts(usable: 4, awaitingWeekAfter: [starts[4].addingTimeInterval(7 * day)], withoutWeather: 0, incomparable: 0, crowded: 0)
        )

        let actual = try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: now
        )

        #expect(actual.earlyLook?.starts == expectedStarts)
        #expect(actual.search == expectedSearch)
    }

    // Five episodes the design can use and a sixth from two days ago: from five, only the episode
    // still waiting for its week after is looked at.
    @Test func fromFiveOnlyTheEpisodesWaitingAreLookedAt() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let day: TimeInterval = 86_400
        let starts = [40.0, 60, 80, 100, 120, 198].map { first.addingTimeInterval($0 * day + 1_200) }
        let examples = (0 ..< 200 * 24).map { index in
            let hour = first.addingTimeInterval(Double(index) * 3_600)
            let isEpisode = starts.contains { $0.timeIntervalSince(hour) >= 0 && $0.timeIntervalSince(hour) < 3_600 }
            return TrainingExample(
                hour: hour,
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: isEpisode ? -8 : -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let now = first.addingTimeInterval(200 * day)
        let expected = [starts[5]]

        let actual = try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: now
        )

        #expect(actual.earlyLook?.starts == expected)
        guard case .checked = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
    }

    // Two episodes ten days apart: their 90-day windows overlap, and each day counts once. The
    // history holds the hours 24 to 399 before the latest, D − 1 to D − 16; the earlier episode
    // started 240 hours before it, so the hours 216 to 263, all of D − 9 and D − 10, are within a day
    // of it. That leaves 14 ordinary days, all in the latest's window and the oldest of them in the
    // earlier's too; the fall over a day came before the hours 300 to 309, on D − 12, in both.
    @Test func overlappingWindowsCountEachDayOnce() {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let start = hour.addingTimeInterval(1_200)
        let earlier = start.addingTimeInterval(-240 * 3_600)
        let examples = (24 ..< 400).map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: (300 ..< 310).contains(hoursBefore) ? -8 : -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start, earlier], calendar: TrainingSet.gregorianInGMT)
        let expected = BaseRate(ordinaryDays: 14, exposedOrdinaryDays: 1)

        let actual = OrdinaryHours(features: design.features, starts: [start, earlier], calendar: TrainingSet.gregorianInGMT)
            .baseRates(before: [start, earlier])[.weatherPressureFellOverDay]

        #expect(actual == expected)
    }

    // Three episodes ten days apart, on D, D − 10 and D − 20, with every hour of the weather from
    // 2,700 hours before the latest: the pressure fell fast at one hour of every fifth day, and over
    // a day at one hour of every eighth, about 1 in 6 and 1 in 8 of the ordinary days. The fast fall
    // came before all three episodes, the fall over a day before the latest and the oldest alone.
    // Both are rare, the fall over a day the rarer, but the one before more episodes shows first, and
    // the other names the two it came before.
    @Test func anEventBeforeMoreEpisodesShowsFirstAndNamesThem() {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let starts = [0.0, 240, 480].map { hour.addingTimeInterval(-$0 * 3_600 + 1_200) }
        let episodeHours = [0, 240, 480]
        let examples = (0 ... 2_700).map { hoursBefore in
            let marked = hoursBefore % 24 == 6
            let fellOverDay = episodeHours.contains(hoursBefore) ? hoursBefore != 240 : marked && hoursBefore / 24 % 8 == 0
            let fellFast = episodeHours.contains(hoursBefore) || marked && hoursBefore / 24 % 5 == 0
            return TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: fellFast ? -4 : 0, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: fellOverDay ? -8 : -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let expectedExposures: [Exposure] = [.weatherPressureFellFast, .weatherPressureFellOverDay]
        let expectedEpisodes = [starts, [starts[0], starts[2]]]

        let actual = OrdinaryHours(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT).earlyLook(at: starts)

        #expect(actual?.signs.map(\.exposure) == expectedExposures)
        #expect(actual?.signs.map(\.episodeStarts) == expectedEpisodes)
        #expect(actual?.starts == starts)
    }

    // An event rare before one episode but common over the days pooled before both doesn't show,
    // though it came before both. The history holds both episodes' hours and the hours 24 to 3,360
    // before the latest, on D; the other started 1,200 hours before it, on D − 50, so its 90 days
    // reach back to D − 140 where the latest's reach D − 90. The fall over a day came before every
    // hour from 2,400 to 3,360 before the latest, D − 100 to D − 140, beyond the latest's window:
    // alone, none of its 88 ordinary days (D − 1 to D − 90 but D − 49 and D − 50, within a day of
    // the other); pooled, 41 of 138, over a quarter.
    @Test func anEventCommonOnThePooledDaysDoesntShow() {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let starts = [hour.addingTimeInterval(1_200), hour.addingTimeInterval(-1_200 * 3_600 + 1_200)]
        let hoursHeld: [Int] = [0, 1_200] + Array(24 ... 3_360)
        let fallen: Set<Int> = Set([0, 1_200] + Array(2_400 ... 3_360))
        let examples = hoursHeld.map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: fallen.contains(hoursBefore) ? -8 : -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let ordinary = OrdinaryHours(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let expectedAlone = [
            EarlySign(
                exposure: .weatherPressureFellOverDay, episodeStarts: [starts[0]], baseRate: BaseRate(ordinaryDays: 88, exposedOrdinaryDays: 0)
            )
        ]
        let expectedPooled = BaseRate(ordinaryDays: 138, exposedOrdinaryDays: 41)

        let alone = ordinary.earlyLook(at: [starts[0]])
        let pooled = ordinary.earlyLook(at: starts)

        #expect(alone?.signs == expectedAlone)
        #expect(ordinary.baseRates(before: starts)[.weatherPressureFellOverDay] == expectedPooled)
        #expect(pooled?.signs.isEmpty == true)
    }

    // Three episodes: the latest at 23:20 on D, one at 10:20 that day, 13 hours before it, and one
    // ten days before. The one within a day of the latest is passed over rather than looked at too,
    // as the weather before it is mostly the latest's: the look takes the latest and the one ten days
    // before, and no event names the same day twice.
    @Test func anEpisodeWithinADayOfALaterOneLookedAtIsPassedOver() throws {
        let hour = Date(timeIntervalSince1970: 1_767_654_000)
        let starts = [0.0, 13, 240].map { hour.addingTimeInterval(-$0 * 3_600 + 1_200) }
        let examples = (0 ... 100 * 24).map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: [0, 13, 240].contains(hoursBefore) ? -8 : -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected = [starts[0], starts[2]]

        let actual = try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: starts[0].addingTimeInterval(3_600)
        )

        #expect(actual.earlyLook?.starts == expected)
        #expect(actual.earlyLook?.signs.map(\.episodeStarts) == [expected])
    }

    // No episodes to look at: no look.
    @Test func noEpisodesGiveNoLook() {
        let actual = OrdinaryHours(features: [:], starts: [], calendar: TrainingSet.gregorianInGMT).earlyLook(at: [])

        #expect(actual == nil)
    }

    // A task cancelled before the early look is taken stops there: below five, with no weather at
    // the episode's hour and so no weather around it to read, nothing else would.
    @Test func aCancelledTaskStopsTheEarlyLooks() async {
        let hour = Date(timeIntervalSince1970: 1_767_607_200)
        let start = hour.addingTimeInterval(1_200)
        let examples = (24 ..< 100).map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(Double(-hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try Insights(
                examples: examples,
                episodes: [MigraineEntry(start: start)],
                calendar: TrainingSet.gregorianInGMT,
                now: start.addingTimeInterval(3_600)
            )
        }

        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }
}
