// The words of the weather around two migraines over a synthetic month shaped like the one the owner
// sent (numbers made up, in GMT), from Nov 20 to 23:00 on Dec 20. Every night the temperature drops
// 11 °C from 20 °C over 18:00 to midnight and the humidity rises 30 points from 50%, both holding
// until 06:00 and back by noon, so a cold, damp night is the person's ordinary one. The pressure
// holds at 1,016 hPa but around two migraines, logged at 22:20 on Dec 14 and 22:10 on Dec 19: from
// 18 hours before each it falls to 1,013.5 at the logged hour, then keeps falling for 15 more hours,
// to 1,003.7 and 1,004.4, and climbs back over 48. On Dec 17 it falls 2 hPa over the 12 hours to
// 21:00 and climbs back over 12. In US English, inches of mercury and Fahrenheit. Each test is
// self-contained.

import Foundation
import InsightsModule
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsFeature

@Suite("InsightsFeature: the words of the weather around a month like the owner's", .timeLimit(.minutes(1)))
struct InsightsOwnerMonthCopyTests {
    // Logging from Nov 21 (a headache then), the summary names the fall to the week's low (rare at
    // night), the night's cooling and dampening (common), all three together, and Dec 17. Logging
    // from the first migraine, nothing is rated, so no qualifier, but the rest stands.
    @Test(arguments: [
        (1_795_221_000.0, "Around both your migraines, the pressure was falling and kept falling for about 15 hours, to the lowest of the "
            + "week (about 29.65 inHg); that's unusual for your nights. The temperature dropped about 20 °F and the humidity rose about "
            + "30 points, all within the same 6 hours; nights often cool and turn damp like this too. On Dec 17 the temperature and the "
            + "humidity did the same, but the pressure stopped falling near 29.95 inHg, and no migraine came."),
        (1_797_286_800, "Around both your migraines, the pressure was falling and kept falling for about 15 hours, to the lowest of the "
            + "week (about 29.65 inHg). The temperature dropped about 20 °F and the humidity rose about 30 points, all within the same "
            + "6 hours. On Dec 17 the temperature and the humidity did the same, but the pressure stopped falling near 29.95 inHg, and no "
            + "migraine came.")
    ] as [(Double, String)])
    func theSummaryOfAMonthLikeTheOwnersSaysWhatTheMigrainesShared(loggingStart: Double, expected: String) throws {
        let first = 498_648
        let last = 499_391
        let episodeHours = [499_246, 499_366]
        let troughs = [1_003.7, 1_004.4]
        let partial = 499_317
        func pressure(_ hour: Int) -> Double {
            for (episode, trough) in zip(episodeHours, troughs) {
                let offset = hour - episode
                if (-18 ... 0).contains(offset) {
                    return 1_016 - 2.5 * Double(offset + 18) / 18
                }
                if (1 ... 15).contains(offset) {
                    return 1_013.5 - (1_013.5 - trough) * Double(offset) / 15
                }
                if (16 ... 63).contains(offset) {
                    return trough + (1_016 - trough) * Double(offset - 15) / 48
                }
            }
            let offset = hour - partial
            if (-12 ... 0).contains(offset) {
                return 1_016 - 2 * Double(offset + 12) / 12
            }
            if (1 ... 12).contains(offset) {
                return 1_014 + 2 * Double(offset) / 12
            }
            return 1_016
        }
        func night(_ hour: Int) -> Double {
            let clock = hour % 24
            switch clock {
            case 18 ..< 24: return Double(clock - 18) / 6
            case 0 ..< 6: return 1
            case 6 ..< 12: return Double(12 - clock) / 6
            default: return 0
            }
        }
        func temperature(_ hour: Int) -> Double {
            20 - 11 * night(hour)
        }
        func humidity(_ hour: Int) -> Double {
            50 + 30 * night(hour)
        }
        func changes(_ level: (Int) -> Double, at hour: Int) -> TrainingExample.ConditionFeatures {
            TrainingExample.ConditionFeatures(
                threeHourChange: hour - 3 >= first ? level(hour) - level(hour - 3) : nil,
                sixHourChange: hour - 6 >= first ? level(hour) - level(hour - 6) : nil,
                twelveHourChange: hour - 12 >= first ? level(hour) - level(hour - 12) : nil,
                twentyFourHourChange: hour - 24 >= first ? level(hour) - level(hour - 24) : nil
            )
        }
        let examples = (first ... last).map { hour in
            let weather = TrainingExample.SeriesFeatures(
                level: pressure(hour),
                rateOfChange: hour - 1 >= first ? pressure(hour) - pressure(hour - 1) : nil,
                threeHourChange: hour - 3 >= first ? pressure(hour) - pressure(hour - 3) : nil,
                sixHourChange: hour - 6 >= first ? pressure(hour) - pressure(hour - 6) : nil,
                twelveHourChange: hour - 12 >= first ? pressure(hour) - pressure(hour - 12) : nil,
                twentyFourHourChange: hour - 24 >= first ? pressure(hour) - pressure(hour - 24) : nil
            )
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: TrainingExample.Features(
                    weather: weather,
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: changes(temperature, at: hour),
                        relativeHumidity: changes(humidity, at: hour)
                    )
                ),
                label: false
            )
        }
        let starts = [Date(timeIntervalSince1970: 1_797_718_200), Date(timeIntervalSince1970: 1_797_286_800)]
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let around = try #require(try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_797_809_400),
            loggingStart: Date(timeIntervalSince1970: loggingStart)
        ).weatherAround)
        let latest = try #require(around.episodes.first)
        let expectedCard = [
            "Dec 19, logged 10:10\u{202F}PM",
            "Pressure 29.93 inHg, falling",
            "Around it: pressure −0.16 inHg (12 h) · temperature −20 °F (6 h) · humidity +30 pts (6 h)",
            "Next day: low 29.66 inHg 15 h later, the week's lowest"
        ]

        let actual = InsightsCopy.summary(around, kind: .migraine, units: units)
        let card = [
            InsightsCopy.episodeHeading(latest.start, units: units),
            InsightsCopy.pressureLine(latest, units: units).text,
            InsightsCopy.aroundLine(latest, units: units)?.text ?? "",
            InsightsCopy.nextDayLine(latest, units: units).text
        ]

        #expect(actual == expected)
        #expect(card == expectedCard)
    }
}
