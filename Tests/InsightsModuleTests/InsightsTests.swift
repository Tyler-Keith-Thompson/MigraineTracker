// Insights over tiny synthetic histories whose odds ratios are worked out by hand: training examples
// only at the hours the episodes and their controls read, the weather's 24-hour change the one
// feature given (so the weather's fall and rise over a day are the two events with data), in GMT,
// where a week is 168 hours. Each test is self-contained.

import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: insights", .timeLimit(.minutes(1)))
struct InsightsTests {
    @Test func noEpisodesNeedFiveMore() throws {
        let expected = PatternSearch.needsMoreEpisodes(
            EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 0, crowded: 0)
        )

        let actual = try Insights(examples: [], episodes: [], calendar: TrainingSet.gregorianInGMT, now: Date(timeIntervalSince1970: 1_800_000_000))

        #expect(actual.search == expected)
        #expect(actual.episodes == 0)
        #expect(actual.triggers.isEmpty)
    }

    // Four episodes with the weather at their hour and a week either side count; two more, one
    // between them with no weather around it and one older than the examples, don't.
    @Test func fourEpisodesWithDataNeedOneMore() throws {
        let start = Date(timeIntervalSince1970: 1_767_607_200)
        let week: TimeInterval = 7 * 86_400
        let starts = (0 ..< 4).map { start.addingTimeInterval(Double($0) * 30 * 86_400) }
        let examples = starts.flatMap { start in
            [-week, 0, week].map { offset in
                TrainingExample(
                    hour: start.addingTimeInterval(offset),
                    features: TrainingExample.Features(
                        weather: TrainingExample.SeriesFeatures(
                            level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                        ),
                        barometer: nil
                    ),
                    label: false
                )
            }
        }
        let withoutData = [start.addingTimeInterval(45 * 86_400), start.addingTimeInterval(-400 * 86_400)]
        let episodes = (starts + withoutData).map { MigraineEntry(start: $0) }
        let expected = PatternSearch.needsMoreEpisodes(
            EpisodeCounts(usable: 4, awaitingWeekAfter: [], withoutWeather: 2, incomparable: 0, crowded: 0)
        )

        let actual = try Insights(
            examples: examples,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        #expect(actual.search == expected)
        #expect(actual.episodes == 6)
    }

    // Five episodes 30 days apart at 10:20, each after a fall of 8 hPa over the day; of their 40
    // controls only one, a week after the first, after a fall (of 7). Every set is informative and its
    // episode exposed: p = (2/9)·(1/9)^4, the estimate infinite, and the lower end the ψ at which that
    // count has a 2.5% chance. The rise is checked too (its answers are known) and stands out nowhere;
    // nothing else has data.
    @Test func fiveEpisodesAfterAFallGiveAPatternWorkedOutByHand() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let starts = (0 ..< 5).map { first.addingTimeInterval(Double($0) * 30 * 86_400 + 20 * 60) }
        func example(at date: Date, change: Double) -> TrainingExample {
            let hour = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
            )
            return TrainingExample(hour: hour, features: TrainingExample.Features(weather: weather, barometer: nil), label: false)
        }
        let week: TimeInterval = 7 * 86_400
        let cases = starts.map { example(at: $0, change: -8) }
        let controls: [TrainingExample] = starts.enumerated().flatMap { index, start in
            let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
            return weeks.map { weeks in
                example(at: start.addingTimeInterval(weeks * week), change: index == 0 && weeks == 1 ? -7 : -1)
            }
        }
        let episodes = starts.map { MigraineEntry(start: $0) }
        let ninths: Double = pow(1.0 / 9, 4)
        let expectedPValue = 2.0 / 9 * ninths
        let expectedLower = 6.377_888_28

        let actual = try Insights(
            examples: cases + controls,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        guard case .checked(let count, let patterns) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        #expect(count == 2)
        let pattern = try #require(patterns.first)
        #expect(patterns.count == 1)
        #expect(pattern.exposure == .weatherPressureFellOverDay)
        #expect(pattern.exposedEpisodes == 5)
        #expect(pattern.episodesWithData == 5)
        #expect(pattern.exposedControls == 1)
        #expect(pattern.controlsWithData == 40)
        #expect(pattern.oddsRatio.estimate == .infinity)
        #expect(abs(pattern.oddsRatio.pValue - expectedPValue) < 1e-15)
        #expect(abs(pattern.oddsRatio.lowerBound - expectedLower) < 1e-6)
        #expect(pattern.certainty == .earlySign)
    }

    // Six episodes, the fall before five. Before three of them it fell before two of their eight
    // controls too; before two more it fell before every control, so those sets tell nothing; the
    // sixth had no fall before it or its controls, so it tells nothing either. The three that count
    // give p = (3/9)^3 = 1/27, about 0.037: past Benjamini-Hochberg at 0.10 over the two events
    // checked (its step 0.05), though not at 0.05 (its step 0.025).
    @Test func aPatternPastTheCorrectionAtTenPercentShowsWithItsCounts() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let starts = (0 ..< 6).map { first.addingTimeInterval(Double($0) * 30 * 86_400 + 20 * 60) }
        func example(at date: Date, change: Double) -> TrainingExample {
            let hour = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
            )
            return TrainingExample(hour: hour, features: TrainingExample.Features(weather: weather, barometer: nil), label: false)
        }
        let week: TimeInterval = 7 * 86_400
        let cases = starts.enumerated().map { index, start in example(at: start, change: index == 5 ? -1 : -8) }
        let controls: [TrainingExample] = starts.enumerated().flatMap { index, start in
            let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
            return weeks.map { weeks in
                let fell = (index < 3 && (weeks == 1 || weeks == 2)) || index == 3 || index == 4
                return example(at: start.addingTimeInterval(weeks * week), change: fell ? -7 : -1)
            }
        }
        let episodes = starts.map { MigraineEntry(start: $0) }
        let expectedPValue: Double = 1.0 / 27

        let actual = try Insights(
            examples: cases + controls,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        guard case .checked(let count, let patterns) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        #expect(count == 2)
        let pattern = try #require(patterns.first)
        #expect(patterns.count == 1)
        #expect(pattern.exposure == .weatherPressureFellOverDay)
        #expect(pattern.exposedEpisodes == 5)
        #expect(pattern.episodesWithData == 6)
        #expect(pattern.exposedControls == 22)
        #expect(pattern.controlsWithData == 48)
        #expect(abs(pattern.oddsRatio.pValue - expectedPValue) < 1e-12)
    }

    // The second episode starts a week and an hour after the first, so the first's control a week on
    // and the second's a week back each fall within a day of the other episode: each loses its pair a
    // week either way, 36 controls in all, and p = (2/7)·(1/7)·(1/9)^3, the fall before the first's
    // control two weeks back counting.
    @Test func controlsWithinADayOfAnotherEpisodeAreLeftOutWithTheirPairs() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200 + 20 * 60)
        let hoursAfterFirst: [Double] = [0, 7 * 24 + 1, 60 * 24, 90 * 24, 120 * 24]
        let starts = hoursAfterFirst.map { first.addingTimeInterval($0 * 3_600) }
        func example(at date: Date, change: Double) -> TrainingExample {
            let hour = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
            )
            return TrainingExample(hour: hour, features: TrainingExample.Features(weather: weather, barometer: nil), label: false)
        }
        let week: TimeInterval = 7 * 86_400
        let controls: [TrainingExample] = starts.enumerated().flatMap { index, start in
            let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
            return weeks.map { weeks in
                example(at: start.addingTimeInterval(weeks * week), change: index == 0 && weeks == -2 ? -7 : -1)
            }
        }
        let cases = starts.map { example(at: $0, change: -8) }
        let episodes = starts.map { MigraineEntry(start: $0) }
        let ninth: Double = pow(1.0 / 9, 3)
        let expectedPValue = 2.0 / 7 * 1.0 / 7 * ninth
        let expectedLower = 5.755_180_61

        let actual = try Insights(
            examples: cases + controls,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        guard case .checked(_, let patterns) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        let pattern = try #require(patterns.first)
        #expect(pattern.controlsWithData == 36)
        #expect(pattern.exposedControls == 1)
        #expect(abs(pattern.oddsRatio.pValue - expectedPValue) < 1e-15)
        #expect(abs(pattern.oddsRatio.lowerBound - expectedLower) < 1e-6)
    }

    // Every episode and every control after a fall: nothing tells them apart, so nothing stands out,
    // though both events were checked.
    @Test func controlsAllExposedShowNoPattern() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let starts = (0 ..< 5).map { first.addingTimeInterval(Double($0) * 30 * 86_400) }
        let week: TimeInterval = 7 * 86_400
        let weeks: [Double] = [-4, -3, -2, -1, 0, 1, 2, 3, 4]
        let hours: [Date] = starts.flatMap { start in weeks.map { start.addingTimeInterval($0 * week) } }
        let examples = hours.map { hour in
            TrainingExample(
                hour: hour,
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -9
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected = PatternSearch.checked(count: 2, patterns: [])

        let actual = try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        #expect(actual.search == expected)
    }

    // No example at any hour: no episode can be compared with ordinary days, so none counts toward
    // the five.
    @Test func episodesWithNoDataDontCountTowardFive() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let episodes = (0 ..< 6).map { MigraineEntry(start: first.addingTimeInterval(Double($0) * 30 * 86_400)) }
        let expected = PatternSearch.needsMoreEpisodes(
            EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 6, incomparable: 0, crowded: 0)
        )

        let actual = try Insights(
            examples: [],
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        #expect(actual.search == expected)
        #expect(actual.episodes == 6)
    }

    // Ten episodes; all ten after a fast fall of the pressure (over 3 hours), six of them after a
    // fall over the day, no control after either. The fast fall's interval starts higher, so it comes
    // first though it is later among the events.
    @Test func patternsComeStrongestFirst() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let starts = (0 ..< 10).map { first.addingTimeInterval(Double($0) * 30 * 86_400) }
        let week: TimeInterval = 7 * 86_400
        func example(at hour: Date, threeHour: Double, day: Double) -> TrainingExample {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: threeHour, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: day
            )
            return TrainingExample(hour: hour, features: TrainingExample.Features(weather: weather, barometer: nil), label: false)
        }
        let cases = starts.enumerated().map { index, start in example(at: start, threeHour: -4, day: index < 6 ? -8 : -1) }
        let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
        let controls: [TrainingExample] = starts.flatMap { start in
            weeks.map { example(at: start.addingTimeInterval($0 * week), threeHour: 0, day: -1) }
        }
        let expected: [Exposure] = [.weatherPressureFellFast, .weatherPressureFellOverDay]

        let actual = try Insights(
            examples: cases + controls,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        guard case .checked(let count, let patterns) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        #expect(count == 3)
        #expect(patterns.map(\.exposure) == expected)
    }

    // An episode at 10:59 reads the hour at 10:00, all that was known before it began, not 11:00.
    @Test func anEpisodeReadsTheWholeHourBeforeItsStart() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let starts = (0 ..< 5).map { first.addingTimeInterval(Double($0) * 30 * 86_400 + 59 * 60) }
        let week: TimeInterval = 7 * 86_400
        func example(at hour: Date, change: Double) -> TrainingExample {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
            )
            return TrainingExample(hour: hour, features: TrainingExample.Features(weather: weather, barometer: nil), label: false)
        }
        let before = starts.map { example(at: $0.addingTimeInterval(-59 * 60), change: -8) }
        let after = starts.map { example(at: $0.addingTimeInterval(60), change: 0) }
        let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
        let controls: [TrainingExample] = starts.flatMap { start in
            weeks.map { example(at: start.addingTimeInterval($0 * week - 59 * 60), change: -1) }
        }
        let expected: [Exposure] = [.weatherPressureFellOverDay]

        let actual = try Insights(
            examples: before + after + controls,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        guard case .checked(_, let patterns) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        #expect(patterns.map(\.exposure) == expected)
    }

    // Ten episodes. Before six the weather's pressure fell over the day, before none of their
    // controls: ten with data and a lower end of 9.42, some evidence. Before nine the barometer's fell
    // fast, before none of their controls; the tenth has no barometer at its hour: nine with data and
    // a lower end of 15.79, an early sign. The surer comes first though its lower end is lower.
    @Test func aSurerPatternComesFirstThoughItsLowerEndIsLower() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let starts = (0 ..< 10).map { first.addingTimeInterval(Double($0) * 30 * 86_400) }
        let week: TimeInterval = 7 * 86_400
        func example(at hour: Date, day: Double, barometer: Double?) -> TrainingExample {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: day
            )
            let barometer = barometer.map { change in
                TrainingExample.SeriesFeatures(
                    level: 1_013, rateOfChange: nil, threeHourChange: change, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                )
            }
            return TrainingExample(hour: hour, features: TrainingExample.Features(weather: weather, barometer: barometer), label: false)
        }
        let cases = starts.enumerated().map { index, start in
            example(at: start, day: index < 6 ? -8 : -1, barometer: index < 9 ? -4 : nil)
        }
        let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
        let controls: [TrainingExample] = starts.flatMap { start in
            weeks.map { example(at: start.addingTimeInterval($0 * week), day: -1, barometer: 0) }
        }
        let expectedExposures: [Exposure] = [.weatherPressureFellOverDay, .barometerPressureFellFast]
        let expectedCertainties: [Certainty] = [.someEvidence, .earlySign]

        let actual = try Insights(
            examples: cases + controls,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        guard case .checked(_, let patterns) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        #expect(patterns.map(\.exposure) == expectedExposures)
        #expect(patterns.map(\.certainty) == expectedCertainties)
        #expect(patterns[0].oddsRatio.lowerBound < patterns[1].oddsRatio.lowerBound)
    }

    // An event that only grows more common week on week, with no tie to the episodes. Five older
    // episodes, on days 0 to 4 of week 4, had no fall before them or any of their controls, so they
    // count but say nothing. Seven recent ones, every day of week 13, the last week of the data,
    // had a fall before them, as every hour of that week did; at their hours in weeks 9 to 12 it fell
    // before 1, 3, 4 and then 6 of the 7. Compared with those earlier weeks alone, the fall would
    // look like a pattern (p = 0.8·0.8·0.6·0.4·0.4·0.2, about 0.012, past the correction); with no
    // week after them to pair with, the recent episodes aren't compared at all, and nothing stands
    // out.
    @Test func aTrendWithNoTieToTheEpisodesShowsNoPattern() throws {
        let weekZero = Date(timeIntervalSince1970: 1_767_607_200)
        let day: TimeInterval = 86_400
        let week = 7 * day
        func moment(week number: Int, day weekday: Int) -> Date {
            weekZero.addingTimeInterval(Double(number) * week + Double(weekday) * day)
        }
        func example(at hour: Date, change: Double) -> TrainingExample {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
            )
            return TrainingExample(hour: hour, features: TrainingExample.Features(weather: weather, barometer: nil), label: false)
        }
        let older = (0 ..< 5).map { moment(week: 4, day: $0) }
        let recent = (0 ..< 7).map { moment(week: 13, day: $0) }
        let olderExamples = (0 ... 8).flatMap { number in (0 ..< 5).map { example(at: moment(week: number, day: $0), change: -1) } }
        let fallsByWeek = [9: 1, 10: 3, 11: 4, 12: 6, 13: 7]
        let recentExamples = (9 ... 13).flatMap { number in
            (0 ..< 7).map { weekday in example(at: moment(week: number, day: weekday), change: weekday < (fallsByWeek[number] ?? 0) ? -8 : -1) }
        }
        let episodes = (older + recent).map { MigraineEntry(start: $0) }
        let expected = PatternSearch.checked(count: 2, patterns: [])

        let actual = try Insights(
            examples: olderExamples + recentExamples,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        #expect(actual.search == expected)
        #expect(actual.episodes == 12)
    }

    // A search whose task is cancelled stops before the first event rather than checking them all.
    // Nothing came before any episode or control, so no event's odds ratio needs a search of its
    // own, and only the check between events can stop it.
    @Test func aCancelledTaskStopsTheSearch() async {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let starts = (0 ..< 5).map { first.addingTimeInterval(Double($0) * 30 * 86_400) }
        let week: TimeInterval = 7 * 86_400
        let weeks: [Double] = [-4, -3, -2, -1, 0, 1, 2, 3, 4]
        let examples = starts.flatMap { start in
            weeks.map { weeks in
                TrainingExample(
                    hour: start.addingTimeInterval(weeks * week),
                    features: TrainingExample.Features(
                        weather: TrainingExample.SeriesFeatures(
                            level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                            twentyFourHourChange: -1
                        ),
                        barometer: nil
                    ),
                    label: false
                )
            }
        }
        let episodes = starts.map { MigraineEntry(start: $0) }

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try Insights(
                examples: examples,
                episodes: episodes,
                calendar: TrainingSet.gregorianInGMT,
                now: Date(timeIntervalSince1970: 1_800_000_000)
            )
        }

        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    // Stress before three, "Hunger" (and "hunger") before two, poor sleep and alcohol before one each:
    // most first, equal counts in the app's order of triggers, a name under its first spelling.
    @Test func triggersNotedAreCountedMostFirst() throws {
        let start = Date(timeIntervalSince1970: 1_767_607_200)
        let hunger = try TriggerName("Hunger")
        let lowerHunger = try TriggerName("hunger")
        let noted = [
            Triggers([.poorSleep, .stress]),
            Triggers([.stress]),
            Triggers([.stress], other: hunger),
            Triggers([], other: lowerHunger),
            Triggers([.alcohol]),
            Triggers()
        ]
        let episodes = noted.enumerated().map { index, triggers in
            MigraineEntry(start: start.addingTimeInterval(Double(index) * 86_400)).replacingTriggers(with: triggers)
        }
        let expected = [
            TriggerCount(trigger: .listed(.stress), episodes: 3),
            TriggerCount(trigger: .named(hunger), episodes: 2),
            TriggerCount(trigger: .listed(.poorSleep), episodes: 1),
            TriggerCount(trigger: .listed(.alcohol), episodes: 1)
        ]

        let actual = try Insights(
            examples: [],
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        #expect(actual.triggers == expected)
    }

    // Before five episodes the triggers noted are still counted, an episode with no weather around
    // it too, though it doesn't count toward the five.
    @Test func triggersAreCountedBeforeFiveEpisodes() throws {
        let start = Date(timeIntervalSince1970: 1_767_607_200)
        let episodes = [MigraineEntry(start: start).replacingTriggers(with: Triggers([.caffeine]))]
        let expected = [TriggerCount(trigger: .listed(.caffeine), episodes: 1)]
        let expectedSearch = PatternSearch.needsMoreEpisodes(
            EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 1, incomparable: 0, crowded: 0)
        )

        let actual = try Insights(
            examples: [],
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        #expect(actual.triggers == expected)
        #expect(actual.search == expectedSearch)
    }
}
