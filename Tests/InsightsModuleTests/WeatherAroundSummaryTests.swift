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

    // After both episodes the pressure dips `dip` hPa over 6 hours, evenly, and climbs back by 12,
    // as the twice-daily tide does: each low is settled and the lowest of its week, as the rest sits
    // at 1,016. A dip of 0.6 or 0.99 hPa is the tide's, so the pressure didn't keep falling and no low
    // is shared; from 1 hPa it is.
    @Test(arguments: [(0.6, false), (0.99, false), (1.0, true)])
    func aLowIsSharedOnlyWhenThePressureFellAHectopascalOrMore(dip: Double, shared: Bool) throws {
        let hour = 499_366
        let episodeHours = [hour, hour - 120]
        let starts = episodeHours.map { Date(timeIntervalSince1970: Double($0) * 3_600 + 1_200) }
        func level(_ candidate: Int) -> Double {
            for episode in episodeHours {
                let offset = candidate - episode
                if (0 ... 6).contains(offset) {
                    return 1_016 - dip * Double(offset) / 6
                }
                if (7 ... 12).contains(offset) {
                    return 1_016 - dip + dip * Double(offset - 6) / 6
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
        let matching = HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)

        let actual = try matching.summary(of: starts, checkedExposures: 0)

        #expect((actual.low != nil) == shared)
        #expect(episodeHours.allSatisfy { matching.lowAhead(from: $0)?.isLowestOfWeek == true && matching.lowAhead(from: $0)?.isSettled == true })
    }

    // After both episodes the pressure falls 1 hPa an hour to 1,010 six hours on, then climbs back
    // by twelve; between them, from H − 60 to H − 50, it sits at 1,000, within 84 hours of both lows.
    // Both kept falling, so the low is shared, though neither was the lowest of its week (1,010 is at
    // or below the person's tenth percentile, 1,016, as most hours sit there): the words say how it
    // stood.
    @Test func aLowIsSharedWhenThePressureKeptFallingAfterMostWhereverItStood() throws {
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

        let expected = SharedLow(episodes: 2, typicalHours: 6, typicalLevel: 1_010, lowestOfWeek: 0, belowTenthPercentile: 2)

        let actual = try HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
            .summary(of: starts, checkedExposures: 0)

        #expect(actual.low == expected)
    }

    // After both episodes, H and H − 120, the pressure falls 1 hPa an hour to 1,010 six hours on
    // and climbs back by twelve: its fall over 12 hours and the low are both shared. From H − 252 the
    // pressure falls the same way to 1,010 at H − 246 and climbs straight back, so at H − 246 it had
    // fallen as far, but didn't keep falling to a low: it matched no part in full (the pressure's part
    // is its fall and its low together), so no day is a near miss.
    @Test func aDayThatMatchedNoPartInFullIsntANearMiss() throws {
        let hour = 499_366
        let episodeHours = [hour, hour - 120]
        let starts = episodeHours.map { Date(timeIntervalSince1970: Double($0) * 3_600 + 1_200) }
        func level(_ candidate: Int) -> Double {
            for trough in episodeHours.map({ $0 + 6 }) + [hour - 246] {
                let offset = candidate - trough
                if (-6 ... 6).contains(offset) {
                    return 1_010 + Double(abs(offset))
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
                        twelveHourChange: level(candidate) - level(candidate - 12),
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let expectedChanges: [WeatherChange] = [.pressureFell]

        let actual = try HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
            .summary(of: starts, checkedExposures: 0)

        #expect(actual.changes.map(\.change) == expectedChanges)
        #expect(actual.low != nil)
        #expect(actual.nearMiss == nil)
    }

    // At both episodes' hours, H and H − 72, the temperature drops 4 °C over 6 hours and the humidity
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
                            threeHourChange: nil,
                            sixHourChange: (episodeHours + [full, partial]).contains(candidate) ? -4 : 0,
                            twelveHourChange: nil,
                            twentyFourHourChange: nil
                        ),
                        relativeHumidity: TrainingExample.ConditionFeatures(
                            threeHourChange: nil,
                            sixHourChange: (episodeHours + [full]).contains(candidate) ? 12 : 0,
                            twelveHourChange: nil,
                            twentyFourHourChange: nil
                        )
                    )
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let expectedShared: [WeatherChange] = [.temperatureFell, .humidityRose]
        let expectedHour = Date(timeIntervalSince1970: Double(partial) * 3_600)
        let expectedMatched: [WeatherChange] = [.temperatureFell]

        let actual = try HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
            .summary(of: starts, checkedExposures: 0)

        #expect(actual.changes.map(\.change) == expectedShared)
        #expect(actual.nearMiss?.hour == expectedHour)
        #expect(actual.nearMiss?.matched == expectedMatched)
    }

    // Both episodes' temperature dropped, 10 °C and 6 °C over 6 hours. A day that dropped 5 °C went
    // as far as one of them, less what a steady temperature moves (1 °C), so it did the same; one
    // that dropped 4.9 didn't. With the humidity's rise of 12 points around both and on neither day,
    // the day is the near miss only when it did the same.
    @Test(arguments: [(-5.0, true), (-4.9, false)])
    func aDayDidTheSameWhenItWentAsFarAsAnEpisodeLessASteadyChange(drop: Double, isNearMiss: Bool) throws {
        let hour = 499_366
        let episodeHours = [hour, hour - 72]
        let day = hour - 240
        let starts = episodeHours.map { Date(timeIntervalSince1970: Double($0) * 3_600 + 1_200) }
        func temperature(_ candidate: Int) -> Double {
            switch candidate {
            case hour: -10
            case hour - 72: -6
            case day: drop
            default: 0
            }
        }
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
                            threeHourChange: nil, sixHourChange: temperature(candidate), twelveHourChange: nil, twentyFourHourChange: nil
                        ),
                        relativeHumidity: TrainingExample.ConditionFeatures(
                            threeHourChange: nil, sixHourChange: episodeHours.contains(candidate) ? 12 : 0, twelveHourChange: nil,
                                twentyFourHourChange: nil
                        )
                    )
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let expectedHour = Date(timeIntervalSince1970: Double(day) * 3_600)

        let actual = try HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
            .summary(of: starts, checkedExposures: 0)

        #expect(actual.changes.first { $0.change == .temperatureFell }?.typicalSize == -8)
        #expect((actual.nearMiss?.hour == expectedHour) == isNearMiss)
    }
}
