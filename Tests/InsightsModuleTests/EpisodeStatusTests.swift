// Where each episode stands in the design at a moment, and what the counts of them say: usable,
// waiting for the week after it, without weather at its hour, or never comparable. In GMT, where a
// week is 168 hours. Each test is self-contained.

import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: where each episode stands", .timeLimit(.minutes(1)))
struct EpisodeStatusTests {
    // Three days after an episode with the weather at its hour and every hour of the five weeks
    // before it: it waits for the week after it, usable from a week after it started.
    @Test func aRecentEpisodeWaitsForTheWeekAfterIt() {
        let start = Date(timeIntervalSince1970: 1_767_607_200 + 1_200)
        let examples = (0 ... 35 * 24).map { hoursBefore in
            TrainingExample(
                hour: Date(timeIntervalSince1970: 1_767_607_200 - Double(hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected: [EpisodeStatus] = [.awaitingWeekAfter(usableFrom: start.addingTimeInterval(7 * 86_400))]

        let actual = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
            .statuses(at: start.addingTimeInterval(3 * 86_400))

        #expect(actual == expected)
    }

    // A second before a week has passed, the episode still waits; at the week, with the weather of
    // that hour in, it can be used.
    @Test(arguments: [(-1.0, false), (0.0, true)])
    func anEpisodeCanBeUsedOnceAWeekHasPassed(offset: TimeInterval, usable: Bool) {
        let start = Date(timeIntervalSince1970: 1_767_607_200 + 1_200)
        let week: TimeInterval = 7 * 86_400
        let examples = [-week, 0, week].map { weeks in
            TrainingExample(
                hour: Date(timeIntervalSince1970: 1_767_607_200 + weeks),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let now = start.addingTimeInterval(week + offset)
        let available = start.addingTimeInterval(week)
        let expected: [EpisodeStatus] = usable ? [.usable] : [.awaitingWeekAfter(usableFrom: available)]
        let present = usable ? examples : Array(examples.prefix(2))

        let actual = CaseCrossover(examples: present, starts: [start], calendar: TrainingSet.gregorianInGMT).statuses(at: now)

        #expect(actual == expected)
    }

    // The second episode starts a week and three hours before the first: the first's week before and
    // the second's week after each fall within a day of the other, so neither's first pair counts. The
    // first waits for two weeks after it, the second for its own two weeks after.
    @Test func anEpisodeWaitsForItsNextPairWhenAnotherEpisodeIsNearItsFirst() {
        let first = Date(timeIntervalSince1970: 1_767_607_200 + 1_200)
        let second = first.addingTimeInterval(-7 * 86_400 + 3 * 3_600)
        let examples = (0 ... 40 * 24).map { hoursBefore in
            TrainingExample(
                hour: Date(timeIntervalSince1970: 1_767_607_200 - Double(hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected: [EpisodeStatus] = [
            .awaitingWeekAfter(usableFrom: first.addingTimeInterval(14 * 86_400)),
            .awaitingWeekAfter(usableFrom: second.addingTimeInterval(14 * 86_400))
        ]

        let actual = CaseCrossover(examples: examples, starts: [first, second], calendar: TrainingSet.gregorianInGMT)
            .statuses(at: first.addingTimeInterval(3_600))

        #expect(actual == expected)
    }

    // No weather at the episode's hour: without weather, however much is around it.
    @Test func anEpisodeWithNoWeatherAtItsHourIsWithoutWeather() {
        let start = Date(timeIntervalSince1970: 1_767_607_200 + 1_200)
        let week: TimeInterval = 7 * 86_400
        let examples = [-week, week].map { weeks in
            TrainingExample(
                hour: Date(timeIntervalSince1970: 1_767_607_200 + weeks),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected: [EpisodeStatus] = [.withoutWeather]

        let actual = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
            .statuses(at: start.addingTimeInterval(60 * 86_400))

        #expect(actual == expected)
    }

    // The weather at the episode's hour and after it, none in the weeks before: it can never be
    // compared, and doesn't wait.
    @Test func anEpisodeWithNoWeatherInTheWeeksBeforeIsIncomparable() {
        let start = Date(timeIntervalSince1970: 1_767_607_200 + 1_200)
        let week: TimeInterval = 7 * 86_400
        let examples = [0, week, 2 * week].map { weeks in
            TrainingExample(
                hour: Date(timeIntervalSince1970: 1_767_607_200 + weeks),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected: [EpisodeStatus] = [.incomparable]

        let actual = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
            .statuses(at: start.addingTimeInterval(86_400))

        #expect(actual == expected)
    }

    // Six episodes from the last week, each with the weather at its hour and the five weeks before:
    // none can be used yet, all six wait, and patterns can start once the fifth of them can be used,
    // a week after the fifth earliest began.
    @Test func sixRecentEpisodesSayWhenPatternsCanStart() throws {
        let hour = Date(timeIntervalSince1970: 1_767_607_200)
        let day: TimeInterval = 86_400
        let starts = (0 ..< 6).map { hour.addingTimeInterval(-Double($0) * day - 2 * 3_600 + 1_200) }
        let examples = (0 ... 45 * 24).map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(-Double(hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expectedCounts = EpisodeCounts(
            usable: 0, awaitingWeekAfter: starts.map { $0.addingTimeInterval(7 * day) }, withoutWeather: 0, incomparable: 0, crowded: 0
        )
        let expectedStart = starts[1].addingTimeInterval(7 * day)

        let actual = try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: hour
        )

        #expect(actual.search == .needsMoreEpisodes(expectedCounts))
        #expect(expectedCounts.moreToLog == 0)
        #expect(expectedCounts.patternsStart == expectedStart)
    }

    // Two usable and one waiting: two more to log, and no date yet. Two usable and three waiting, given
    // out of order: none to log, and patterns start when the third waiting can be used.
    @Test func theCountsSayHowManyMoreAndWhen() {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let second = first.addingTimeInterval(86_400)
        let third = first.addingTimeInterval(2 * 86_400)
        let short = EpisodeCounts(usable: 2, awaitingWeekAfter: [first], withoutWeather: 1, incomparable: 0, crowded: 0)
        let enough = EpisodeCounts(usable: 2, awaitingWeekAfter: [third, first, second], withoutWeather: 0, incomparable: 0, crowded: 0)
        let expectedOrder = [first, second, third]

        let actual = [short.moreToLog, enough.moreToLog]

        #expect(actual == [2, 0])
        #expect(short.patternsStart == nil)
        #expect(enough.patternsStart == third)
        #expect(enough.awaitingWeekAfter == expectedOrder)
    }

    // No episodes: five to log. Five usable: none, and no date to wait for.
    @Test func theCountsAtTheirEnds() {
        let none = EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 0, crowded: 0)
        let five = EpisodeCounts(usable: 5, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 0, crowded: 0)

        let actual = [none.moreToLog, five.moreToLog]

        #expect(actual == [5, 0])
        #expect(none.patternsStart == nil)
        #expect(five.patternsStart == nil)
    }

    // The weather at the episode's hour, the four weeks before it and an hour seven weeks after it,
    // none at the weeks after it: two months on, the history has passed every week after it without
    // weather, so it no longer waits and can't be compared.
    @Test func anEpisodeWhoseWeeksAfterPassedWithoutWeatherDoesntWait() {
        let start = Date(timeIntervalSince1970: 1_767_607_200 + 1_200)
        let week: TimeInterval = 7 * 86_400
        let examples = [0, -week, -2 * week, -3 * week, -4 * week, 7 * week].map { weeks in
            TrainingExample(
                hour: Date(timeIntervalSince1970: 1_767_607_200 + weeks),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected: [EpisodeStatus] = [.incomparable]

        let actual = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
            .statuses(at: start.addingTimeInterval(60 * 86_400))

        #expect(actual == expected)
    }

    // The weather at the episode's hour and the four weeks before it, the history reaching no
    // further: ten days on, a week after it has passed but the fill hasn't brought its weather in
    // yet, so it still waits, usable from now rather than a day already gone.
    @Test func anEpisodeWaitsWhileTheHistoryHasntReachedItsWeekAfter() {
        let start = Date(timeIntervalSince1970: 1_767_607_200 + 1_200)
        let week: TimeInterval = 7 * 86_400
        let examples = [0, -week, -2 * week, -3 * week, -4 * week].map { weeks in
            TrainingExample(
                hour: Date(timeIntervalSince1970: 1_767_607_200 + weeks),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let now = start.addingTimeInterval(10 * 86_400)
        let expected: [EpisodeStatus] = [.awaitingWeekAfter(usableFrom: now)]

        let actual = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT).statuses(at: now)

        #expect(actual == expected)
    }

    // The history reaches three hours before the episode, every hour of the five weeks before: the
    // fill hasn't come to its hour yet, so it waits for the weeks after it rather than lacking the
    // weather. An episode the history reaches past with no weather at its hour still lacks it.
    @Test func anEpisodeLaterThanTheHistoryWaitsRatherThanLacksWeather() {
        let hour = Date(timeIntervalSince1970: 1_767_607_200)
        let start = hour.addingTimeInterval(1_200)
        let gap = hour.addingTimeInterval(-10 * 86_400 + 1_200)
        let examples = (3 ... 35 * 24).filter { $0 != 240 }.map { hoursBefore in
            TrainingExample(
                hour: hour.addingTimeInterval(-Double(hoursBefore) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected: [EpisodeStatus] = [.awaitingWeekAfter(usableFrom: start.addingTimeInterval(7 * 86_400)), .withoutWeather]

        let actual = CaseCrossover(examples: examples, starts: [start, gap], calendar: TrainingSet.gregorianInGMT)
            .statuses(at: start.addingTimeInterval(3_600))

        #expect(actual == expected)
    }

    // Someone logging every day for 60 days, at 10:20 to 14:20: every week before and after each
    // falls within a day of another, so none can ever be compared, though the weather is all there.
    // Every one is counted as too close to another, none as waiting or still to log.
    @Test func dailyEpisodesAreAllTooCloseToCompare() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let day: TimeInterval = 86_400
        let starts = (0 ..< 60).map { first.addingTimeInterval(Double($0) * day + Double($0 % 5) * 3_600 + 1_200) }
        let examples = (-30 * 24 ... 60 * 24 + 6).map { index in
            TrainingExample(
                hour: first.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected = PatternSearch.needsMoreEpisodes(
            EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 60, crowded: 60)
        )

        let actual = try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: starts[59].addingTimeInterval(3_600)
        )

        #expect(actual.search == expected)
    }

    // Two episodes 50 days apart with every hour of the weather from 100 days before the first to
    // now, but a day missing in each of the four weeks before the first, at its hour: the first can
    // never be compared, as no other episode is near it but the weather of each pair is missing; the
    // second can be used.
    @Test func aWeatherGapInEachControlWeekLeavesAnEpisodeIncomparable() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let day: TimeInterval = 86_400
        let starts = [first.addingTimeInterval(1_200), first.addingTimeInterval(50 * day + 1_200)]
        let missingDays: Set<Int> = [-7, -14, -21, -28]
        let examples = (-100 * 24 ... 100 * 24).filter { !missingDays.contains(Int((Double($0) / 24).rounded(.down))) }.map { index in
            TrainingExample(
                hour: first.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected = PatternSearch.needsMoreEpisodes(
            EpisodeCounts(usable: 1, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 1, crowded: 0)
        )

        let actual = try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: first.addingTimeInterval(100 * day)
        )

        #expect(actual.search == expected)
    }

    // Three episodes usable long ago and two from the last week, the second a week and three hours
    // before the first, so each one's first pair falls within a day of the other and each waits for
    // its pair two weeks after. Patterns start when the second of those two can be used, which is
    // the latest's two weeks after, not its one.
    @Test func patternsStartFromAPairBeyondTheFirstWeek() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let day: TimeInterval = 86_400
        let latest = first.addingTimeInterval(195 * day + 1_200)
        let earlier = latest.addingTimeInterval(-7 * day + 3 * 3_600)
        let starts = [40.0, 60, 80].map { first.addingTimeInterval($0 * day + 1_200) } + [earlier, latest]
        let examples = (0 ... 195 * 24 + 1).map { index in
            TrainingExample(
                hour: first.addingTimeInterval(Double(index) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expectedCounts = EpisodeCounts(
            usable: 3,
            awaitingWeekAfter: [earlier.addingTimeInterval(14 * day), latest.addingTimeInterval(14 * day)],
            withoutWeather: 0,
            incomparable: 0,
            crowded: 0
        )
        let expectedStart = latest.addingTimeInterval(14 * day)

        let actual = try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: latest.addingTimeInterval(3_600)
        )

        #expect(actual.search == .needsMoreEpisodes(expectedCounts))
        #expect(expectedCounts.patternsStart == expectedStart)
    }
}
