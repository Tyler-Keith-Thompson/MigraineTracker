// One episode's card against the person's ordinary days at the same clock hour, over tiny synthetic
// histories counted by hand. In GMT. Episodes start at 22:20 on Dec 19, so their whole hour of UTC,
// H, is 499,366 (22:00), and the same clock hour k days before is H − 24k. Each test is
// self-contained.

import Foundation
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: the card of one episode's weather", .timeLimit(.minutes(1)))
struct WeatherAroundEpisodeTests {
    // A change is steady under its quantity's smallest notable change whichever way it went: 1 hPa,
    // 2 °C, 5 points, each named at the edge and steady just under it, a fall or a rise.
    @Test(arguments: [
        (WeatherQuantity.pressure, -1.0, false), (.pressure, 1, false), (.pressure, -0.99, true), (.pressure, 0.99, true),
        (.temperature, -2, false), (.temperature, 1.99, true), (.humidity, 5, false), (.humidity, -4.99, true)
    ])
    func aChangeIsSteadyOnlyWhenSmallEitherWay(quantity: WeatherQuantity, change: Double, expected: Bool) {
        let sut = ChangeBefore(quantity: quantity, hours: 3, change: change, rate: nil)

        let actual = sut.isSteady

        #expect(actual == expected)
    }

    // After the logged hour the temperature drops 4 °C over 3 hours at H + 1 and 6 at H + 2, and
    // nothing else moves: the card names the 3-hour drop alone, at its largest, 6; the humidity, known
    // and still, isn't named.
    @Test func anEventAfterIsNamedOnlyWhenItCameAndAtItsLargest() throws {
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = ((hour - 20 * 24) ... (hour + 30)).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            threeHourChange: candidate == hour + 1 ? -4 : candidate == hour + 2 ? -6 : 0,
                            sixHourChange: nil,
                            twelveHourChange: nil,
                            twentyFourHourChange: nil
                        ),
                        relativeHumidity: TrainingExample.ConditionFeatures(
                            threeHourChange: 0, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                        )
                    )
                ),
                label: false
            )
        }
        let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)
        let expectedEvents: [HourMatchedEvent] = [.temperatureDroppedOverThreeHours]
        let expectedSize = -6.0

        let actual = try #require(HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).weather(at: start))

        #expect(actual.after.map(\.event) == expectedEvents)
        #expect(actual.after.first?.size == expectedSize)
    }

    // Another episode at 22:20 on Dec 17 puts H − 24 and H − 48 within a day of it, so of the ten
    // days before, eight are ordinary: the card's rate for the pressure's 3-hour fall counts eight.
    @Test func ordinaryDaysLeaveOutTheHoursNearAnotherEpisode() throws {
        let hour = 499_366
        let starts = [hour, hour - 48].map { Date(timeIntervalSince1970: Double($0) * 3_600 + 1_200) }
        let examples = ((hour - 10 * 24) ... hour).map { candidate in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016,
                        rateOfChange: nil,
                        threeHourChange: candidate == hour ? -3 : 0,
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
        let expected = BaseRate(ordinaryDays: 8, exposedOrdinaryDays: 0)

        let matching = HourMatching(features: design.features, starts: starts, calendar: TrainingSet.gregorianInGMT)
        let weather = try #require(matching.weather(at: starts[0]))
        let actual = weather.before.first { $0.quantity == .pressure && $0.hours == 3 }?.rate

        #expect(actual == expected)
    }
}
