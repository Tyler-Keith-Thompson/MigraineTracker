// What the latest episodes shared, over tiny synthetic histories counted by hand. In GMT. The
// latest episode starts at 22:20 on Dec 19, so its whole hour of UTC, H, is 499,366 (22:00); the
// other one five days before, at H − 120. The pressure stays at 1,016 hPa but where a test says.
// Each test is self-contained.

import Foundation
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: what the latest episodes shared", .timeLimit(.minutes(1)))
struct WeatherAroundSummaryTests {
    // After H the pressure falls 1 hPa an hour to 1,010 at H + 6, then climbs back by H + 12; after
    // H − 120 it dips a quarter of a hectopascal for an hour, the lowest of its week, and climbs
    // back, so that low is settled too, but the pressure didn't keep falling. One of two kept
    // falling, which isn't most, so no low is shared.
    @Test func aLowIsSharedOnlyWhenThePressureKeptFallingAfterMost() throws {
        let hour = 499_366
        let starts = [hour, hour - 120].map { Date(timeIntervalSince1970: Double($0) * 3_600 + 1_200) }
        func level(_ candidate: Int) -> Double {
            let offset = candidate - hour
            if offset == -119 {
                return 1_015.75
            }
            if (0 ... 6).contains(offset) {
                return 1_016 - Double(offset)
            }
            if (7 ... 12).contains(offset) {
                return 1_010 + Double(offset - 6)
            }
            return 1_016
        }
        let examples = ((hour - 30 * 24) ... (hour + 30)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: level(candidate),
                        rateOfChange: nil,
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)

        let actual = try HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
            .summary(of: starts, checkedExposures: 0)

        #expect(actual.low == nil)
    }

    // After both episodes the pressure falls 1 hPa an hour to 1,010 six hours on, then climbs back
    // by twelve; between them, from H − 60 to H − 50, it sits at 1,000, within 84 hours of both lows.
    // Both kept falling, but neither low was the lowest of its week, and 1,010 isn't the person's
    // own low (their tenth percentile is 1,016), so no low is shared.
    @Test func aLowIsSharedOnlyWhenItWasTheLowestOfTheWeekOrThePersonsOwn() throws {
        let hour = 499_366
        let episodeHours = [hour, hour - 120]
        let starts = episodeHours.map { Date(timeIntervalSince1970: Double($0) * 3_600 + 1_200) }
        func level(_ candidate: Int) -> Double {
            if (hour - 60 ... hour - 50).contains(candidate) {
                return 1_000
            }
            for episode in episodeHours {
                let offset = candidate - episode
                if (0 ... 6).contains(offset) {
                    return 1_016 - Double(offset)
                }
                if (7 ... 12).contains(offset) {
                    return 1_010 + Double(offset - 6)
                }
            }
            return 1_016
        }
        let examples = ((hour - 30 * 24) ... (hour + 30)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: level(candidate),
                        rateOfChange: nil,
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)

        let actual = try HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
            .summary(of: starts, checkedExposures: 0)

        #expect(actual.low == nil)
    }

    // At both episodes' hours, H and H − 72, the temperature drops 4 °C over 3 hours and the humidity
    // rises 12 points, both shared. On Dec 9 at 22:00 (H − 240) both happen too, with no episode; on
    // Dec 4 at 22:00 (H − 360) only the drop. A day that matched in full isn't a near miss, so the
    // near miss is Dec 4, the latest of the days that matched in part.
    @Test func aDayThatMatchedEverySharedChangeIsntANearMiss() throws {
        let hour = 499_366
        let episodeHours = [hour, hour - 72]
        let full = hour - 240
        let partial = hour - 360
        let starts = episodeHours.map { Date(timeIntervalSince1970: Double($0) * 3_600 + 1_200) }
        let examples = ((hour - 30 * 24) ... (hour + 30)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            threeHourChange: (episodeHours + [full, partial]).contains(candidate) ? -4 : 0,
                            sixHourChange: nil,
                            twelveHourChange: nil,
                            twentyFourHourChange: nil
                        ),
                        relativeHumidity: TrainingExample.ConditionFeatures(
                            threeHourChange: (episodeHours + [full]).contains(candidate) ? 12 : 0,
                            sixHourChange: nil,
                            twelveHourChange: nil,
                            twentyFourHourChange: nil
                        )
                    )
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let expectedShared: [HourMatchedEvent] = [.temperatureDroppedOverThreeHours, .humidityRoseOverThreeHours]
        let expectedHour = Date(timeIntervalSince1970: Double(partial) * 3_600)
        let expectedMatched: [HourMatchedEvent] = [.temperatureDroppedOverThreeHours]

        let actual = try HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
            .summary(of: starts, checkedExposures: 0)

        #expect(actual.changes.map(\.event) == expectedShared)
        #expect(actual.nearMiss?.hour == expectedHour)
        #expect(actual.nearMiss?.matched == expectedMatched)
    }
}
