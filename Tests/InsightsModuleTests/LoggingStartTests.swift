// Hours before the person began logging are unknown, never ordinary: no episode logged then doesn't
// mean none came. Over tiny synthetic histories counted by hand, in GMT. Episodes start at 22:20 on
// Dec 19, so their whole hour of UTC, H, is 499,366 (22:00); the same clock hour k days before is
// H − 24k. Each test is self-contained.

import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: nothing before the person began logging is ordinary", .timeLimit(.minutes(1)))
struct LoggingStartTests {
    // The person began logging at the start of their earliest entry, of any kind; with none, there
    // is no start.
    @Test func loggingBeganAtTheEarliestEntryOfAnyKind() {
        let earliest = Date(timeIntervalSince1970: 1_797_000_000)
        let entries = [
            MigraineEntry(start: Date(timeIntervalSince1970: 1_797_718_200)),
            MigraineEntry(start: earliest, kind: .headache),
            MigraineEntry(start: Date(timeIntervalSince1970: 1_797_286_800))
        ]

        let actual = Insights.loggingStart(of: entries)

        #expect(actual == earliest)
        #expect(Insights.loggingStart(of: []) == nil)
    }

    // The weather every hour of the five weeks either side of an episode. Logging from 15 days before
    // it, the pairs one and two weeks out count and it can be used; from a day before, every pair's
    // week before came earlier, so it came too soon after logging began, counted as incomparable.
    @Test(arguments: [(15, EpisodeStatus.usable), (1, .tooSoonAfterLoggingBegan)])
    func aPairWhoseWeekBeforePredatesLoggingIsLeftOut(daysLogged: Int, expected: EpisodeStatus) {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = ((hour - 35 * 24) ... (hour + 35 * 24)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: -1
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let loggingStart = start.addingTimeInterval(Double(-daysLogged) * 86_400)
        let expectedTooSoon = expected == .tooSoonAfterLoggingBegan ? 1 : 0

        let actual = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT, loggingStart: loggingStart)
            .statuses(at: start.addingTimeInterval(40 * 86_400))
        let counts = EpisodeCounts(statuses: actual)

        #expect(actual == [expected])
        #expect(counts.tooSoonAfterLoggingBegan == expectedTooSoon)
        #expect(counts.incomparable == expectedTooSoon)
        #expect(counts.crowded == 0)
    }

    // Twenty days of hours before the day of an episode, D − 20 to D − 1, the pressure falling over
    // a day at noon of each (the hours of D itself are within a day of the episode). Logging from
    // midnight on D − 10, the early look's ordinary days are D − 10 to D − 1 alone.
    @Test func theEarlyLooksOrdinaryDaysStartWhenLoggingBegan() {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = ((hour - 22 - 20 * 24) ... hour).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                        twentyFourHourChange: candidate % 24 == 12 ? -8 : 0
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let loggingStart = Date(timeIntervalSince1970: Double(hour - 22 - 10 * 24) * 3_600)
        let expectedLogged = BaseRate(ordinaryDays: 10, exposedOrdinaryDays: 10)
        let expectedAll = BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 20)

        let logged = OrdinaryHours(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT, loggingStart: loggingStart)
        let all = OrdinaryHours(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let actual = logged.baseRates(before: [start])[.weatherPressureFellOverDay]

        #expect(actual == expectedLogged)
        #expect(all.baseRates(before: [start])[.weatherPressureFellOverDay] == expectedAll)
    }

    // Every night of the 20 days before the episode the pressure fell 2 hPa over the 12 hours to
    // 22:00, as before the episode. Logging from 22:00 on D − 10, the card rates the fall against D − 2
    // to D − 10 alone (D − 1's window reaches within a day of the episode); logging from a minute after
    // it, D − 10 is left out too.
    @Test(arguments: [(0.0, 9), (60, 8)])
    func theCardsOrdinaryDaysStartWhenLoggingBegan(secondsAfter: Double, expectedDays: Int) throws {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = ((hour - 20 * 24) ... hour).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil,
                        twelveHourChange: candidate % 24 == 22 ? -2 : 0, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let loggingStart = Date(timeIntervalSince1970: Double(hour - 240) * 3_600 + secondsAfter)
        let expected = BaseRate(ordinaryDays: expectedDays, exposedOrdinaryDays: expectedDays)

        let matching = HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT, loggingStart: loggingStart)
        let actual = try #require(matching.weather(at: start)).around.first { $0.quantity == .pressure }?.rate

        #expect(actual == expected)
    }

    // The episode shares the temperature's drop of 5 °C and the humidity's rise of 15 points over 6
    // hours; H − 100 brought the drop alone, the near miss when every hour may be ordinary. Logging
    // from an hour after it, its window begins before logging began, so no day is named.
    @Test(arguments: [(nil, true), (Optional(-99), false)] as [(Int?, Bool)])
    func aNearMissIsNeverBeforeLoggingBegan(loggedFrom: Int?, named: Bool) throws {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let days: [Int: [Double]] = [hour: [-5, 15], hour - 100: [-5, 0]]
        let examples = ((hour - 20 * 24) ... (hour + 8)).map { candidate in
            let changes = days[candidate] ?? [0, 0]
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            threeHourChange: 0, sixHourChange: changes[0], twelveHourChange: 0, twentyFourHourChange: 0
                        ),
                        relativeHumidity: TrainingExample.ConditionFeatures(
                            threeHourChange: 0, sixHourChange: changes[1], twelveHourChange: 0, twentyFourHourChange: 0
                        )
                    )
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let loggingStart = loggedFrom.map { Date(timeIntervalSince1970: Double(hour + $0) * 3_600) }
        let expectedHour = named ? Date(timeIntervalSince1970: Double(hour - 100) * 3_600) : nil

        let actual = try HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT, loggingStart: loggingStart)
            .summary(of: [start], checkedExposures: 0)

        #expect(actual.changes.count == 2)
        #expect(actual.nearMiss?.hour == expectedHour)
    }

    // Logging began at the first of two migraines, with the weather all around both: the second's
    // weeks before came before logging began, so neither can be compared yet, but the early look
    // still reads the weather around both, and the summary says what they shared.
    @Test func theSummaryStandsWhenLoggingBeganAtTheFirstEpisode() throws {
        let hour = 499_366
        let episodeHours = [hour, hour - 120]
        let starts = episodeHours.map { Date(timeIntervalSince1970: Double($0) * 3_600 + 1_200) }
        let examples = ((hour - 30 * 24) ... (hour + 30)).map { candidate in
            let episode = episodeHours.contains(candidate)
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: 0, sixHourChange: 0, twelveHourChange: episode ? -3 : 0,
                            twentyFourHourChange: 0
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            threeHourChange: 0, sixHourChange: episode ? -6 : 0, twelveHourChange: 0, twentyFourHourChange: 0
                        )
                    )
                ),
                label: false
            )
        }
        let expectedShared: [WeatherChange] = [.pressureFell, .temperatureFell]

        let actual = try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: Double(hour + 30) * 3_600),
            loggingStart: starts[1]
        )

        #expect(actual.search == .needsMoreEpisodes(EpisodeCounts(
            usable: 0, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 2, crowded: 0, tooSoonAfterLoggingBegan: 2
        )))
        #expect(actual.earlyLook?.starts == starts)
        #expect(actual.weatherAround?.summary.changes.map(\.change) == expectedShared)
        #expect(actual.weatherAround?.summary.changes.allSatisfy { $0.rate == nil } == true)
        // No event of the early look's or the summary's has a week of ordinary days to say how rare.
        #expect(actual.weatherAround?.summary.checked == 0)
    }
}
