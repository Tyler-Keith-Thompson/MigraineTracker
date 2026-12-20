// The weather around the latest episodes at the edges of what a window reads: an ordinary day whose
// hours after reach an episode, a low still falling where the history ends, the three together
// alone, and the near miss a summary can describe. Over tiny synthetic histories counted by hand, in
// GMT. Episodes start on Dec 19, their whole hour of UTC, H, 499,366 (22:00); the same clock hour k
// days before is H − 24k. Each test is self-contained.

import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: what the windows around the latest episodes read", .timeLimit(.minutes(1)))
struct WeatherAroundWindowTests {
    // An episode at 22:10 reaches back to 22:10 the day before, so of the day before's window,
    // 22:00 through 06:00, every hour from 23:00 on is within a day of it. The temperature drops 4 °C
    // over 3 hours at 03:00 that night, the episode's lead-in, and 2 hours after the episode; every
    // other hour of the 20 days before holds still. The day before is left out, so the drop after
    // the episode came on none of the 19 ordinary nights, rather than on 1 of 20.
    @Test func anOrdinaryDayWhoseWindowReachesAnEpisodeIsLeftOut() {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 600)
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
                            threeHourChange: candidate == hour - 19 || candidate == hour + 2 ? -4 : 0,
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
        let expected = BaseRate(ordinaryDays: 19, exposedOrdinaryDays: 0)

        let actual = HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).weather(at: start)

        #expect(actual?.after.first { $0.event == .temperatureDroppedOverThreeHours }?.rate == expected)
    }

    // The pressure falls half a hectopascal an hour from the episode's hour: in one history to the
    // last hour it holds, 10 hours after; in the other through the whole day after and then holds
    // there for 6 more hours, never rising. Either low is still open, though it is the lowest of the
    // week the history holds, so the summary shares no low.
    @Test(arguments: [(10, 10), (24, 30)])
    func aLowStillFallingIsNotShared(fallHours: Int, lastOffset: Int) throws {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = ((hour - 10 * 24) ... (hour + lastOffset)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016 - 0.5 * Double(min(max(candidate - hour, 0), fallHours)),
                        rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let matching = HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let low = try #require(matching.lowAhead(from: hour))

        let actual = try matching.summary(of: [start], checkedExposures: 0)

        #expect(low.keptFalling && low.isLowestOfWeek && !low.isSettled)
        #expect(actual.low == nil)
    }

    // Over the 6 hours to the episode the pressure falls 2 hPa, the temperature drops 3.5 °C and the
    // humidity rises 12 points: short of each one's own event, but all three together, which no
    // ordinary night of the 20 before brought. That is all the summary shares.
    @Test func theThreeTogetherCanBeAllThatIsShared() throws {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = ((hour - 20 * 24) ... (hour + 8)).map { candidate in
            let episode = candidate == hour
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: 0, sixHourChange: episode ? -2 : 0,
                        twelveHourChange: episode ? -2 : 0, twentyFourHourChange: 0
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            threeHourChange: 0, sixHourChange: episode ? -3.5 : 0, twelveHourChange: 0, twentyFourHourChange: 0
                        ),
                        relativeHumidity: TrainingExample.ConditionFeatures(
                            threeHourChange: 0, sixHourChange: episode ? 12 : 0, twelveHourChange: 0, twentyFourHourChange: 0
                        )
                    )
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expected: [HourMatchedEvent] = [.pressureFellAsAirCooledAndDampened]

        let actual = try HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT)
            .summary(of: [start], checkedExposures: 0)

        #expect(actual.changes.map(\.event) == expected)
        #expect(actual.low == nil)
        #expect(!actual.isEmpty)
    }

    // The episode shares the temperature's drops over 3 and 6 hours and the humidity's rises over 3
    // and 6. Of the days before it: H − 30 brought both of the temperature's drops, but its day after
    // reaches the hours within a day of the episode, so it isn't ordinary; H − 50 brought the
    // temperature's drop over 3 hours and the humidity's rise over 3, two events but neither part
    // whole, which no words could describe; H − 200 brought all four, no near miss. With them alone
    // there is no near miss. With H − 100 and H − 130 too, each bringing both of the temperature's
    // drops, the near miss is H − 100, the nearest day whose words can say the temperature did the
    // same but the humidity didn't.
    @Test(arguments: [true, false])
    func theNearMissMatchesAPartOfTheWeatherWhole(withWholeDays: Bool) throws {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let both: [Double] = [-3, -5, 0, 0]
        var days: [Int: [Double]] = [
            hour: [-3, -5, 10, 15],
            hour - 30: both,
            hour - 50: [-3, 0, 10, 0],
            hour - 200: [-3, -5, 10, 15]
        ]
        if withWholeDays {
            days[hour - 100] = both
            days[hour - 130] = both
        }
        let examples = ((hour - 20 * 24) ... (hour + 8)).map { candidate in
            let changes = days[candidate] ?? [0, 0, 0, 0]
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            threeHourChange: changes[0], sixHourChange: changes[1], twelveHourChange: 0, twentyFourHourChange: 0
                        ),
                        relativeHumidity: TrainingExample.ConditionFeatures(
                            threeHourChange: changes[2], sixHourChange: changes[3], twelveHourChange: 0, twentyFourHourChange: 0
                        )
                    )
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expectedShared: [HourMatchedEvent] = [
            .temperatureDroppedOverThreeHours, .temperatureDroppedOverSixHours, .humidityRoseOverThreeHours, .humidityRoseOverSixHours
        ]
        let expectedHour = withWholeDays ? Date(timeIntervalSince1970: Double(hour - 100) * 3_600) : nil
        let expectedMatched: [HourMatchedEvent]? = withWholeDays ? [.temperatureDroppedOverThreeHours, .temperatureDroppedOverSixHours] : nil
        let expectedMissed: [HourMatchedEvent]? = withWholeDays ? [.humidityRoseOverThreeHours, .humidityRoseOverSixHours] : nil

        let actual = try HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT)
            .summary(of: [start], checkedExposures: 0)

        #expect(actual.changes.map(\.event) == expectedShared)
        #expect(actual.nearMiss?.hour == expectedHour)
        #expect(actual.nearMiss?.matched == expectedMatched)
        #expect(actual.nearMiss?.missed == expectedMissed)
    }

    // A low is settled once the history reaches the whole day after and the pressure rose after it:
    // not before the day after is in, even once it rose, nor while it hasn't risen.
    @Test(arguments: [(10, true, false), (24, false, false), (24, true, true)])
    func aLowIsSettledOnceTheDayAfterIsInAndThePressureRose(hoursKnown: Int, roseAfter: Bool, expected: Bool) {
        let low = LowAhead(
            startLevel: 1_016, lowLevel: 1_010, hoursToLow: 6, hoursKnown: hoursKnown, roseAfter: roseAfter,
            isLowestOfWeek: true, isBelowTenthPercentile: false
        )

        let actual = low.isSettled

        #expect(actual == expected)
    }
}
