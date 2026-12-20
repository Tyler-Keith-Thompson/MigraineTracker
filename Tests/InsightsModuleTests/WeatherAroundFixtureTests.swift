// The weather around the latest episodes over a synthetic week shaped like the one the owner sent
// (numbers made up, in GMT): a month of ordinary weather from Nov 20, the pressure at 1,016 hPa, the
// temperature swinging 2 °C either side of 10 °C (warmest at 15:00) and the humidity 8 points either
// side of 60% (dampest at 04:00), none of which crosses a threshold. Two migraines, logged at 19:20
// on Dec 14 and 22:10 on Dec 19: over the 6 hours to each logged hour the temperature drops 10 °C
// and the humidity rises 25 points, and from 18 hours before it the pressure falls to 1,013.5 hPa at
// the logged hour, then keeps falling for 15 more hours, to 1,003.7 and 1,004.4 hPa, and climbs back
// over 48. On Dec 12 the temperature drops 12 °C and the humidity rises 30 points over the 6 hours
// to 07:00, but the pressure falls only to 1,014 hPa over the 12 hours to then and holds there. The
// history ends at 23:00 on Dec 20. Each test is self-contained.

import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: the weather around the latest episodes, a week like the owner's", .timeLimit(.minutes(1)))
struct WeatherAroundFixtureTests {
    // Both migraines share the pressure's fall over 12 hours inside the 8 hours after, the low within
    // the 24 hours after, both temperature drops, both humidity rises and all three together; the
    // pressure kept falling for 15 hours after each to the lowest of its week; and Dec 12 is the
    // nearest ordinary day that brought the temperature and humidity without the pressure.
    @Test func aWeekLikeTheOwnersSharesTheFallsAndTheLowAndNamesDecemberTwelfth() throws {
        let first = 498_648
        let last = 499_391
        let episodeHours = [499_243, 499_366]
        let troughs = [1_003.7, 1_004.4]
        let partial = 499_183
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
        func turn(_ hour: Int, size: Double, partialSize: Double) -> Double {
            for episode in episodeHours {
                let offset = hour - episode
                if (-6 ... 0).contains(offset) {
                    return size * Double(offset + 6) / 6
                }
                if (1 ... 24).contains(offset) {
                    return size * Double(24 - offset) / 24
                }
            }
            let offset = hour - partial
            if (-6 ... 0).contains(offset) {
                return partialSize * Double(offset + 6) / 6
            }
            if (1 ... 24).contains(offset) {
                return partialSize * Double(24 - offset) / 24
            }
            return 0
        }
        func temperature(_ hour: Int) -> Double {
            10 + 2 * cos(Double(hour % 24 - 15) / 24 * 2 * .pi) + turn(hour, size: -10, partialSize: -12)
        }
        func humidity(_ hour: Int) -> Double {
            60 + 8 * cos(Double(hour % 24 - 4) / 24 * 2 * .pi) + turn(hour, size: 25, partialSize: 30)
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
        let starts = [Date(timeIntervalSince1970: 1_797_718_200), Date(timeIntervalSince1970: 1_797_276_000)]
        let expectedShared: [HourMatchedEvent] = [
            .pressureFellOverTwelveHours, .pressureLow, .temperatureDroppedOverThreeHours, .temperatureDroppedOverSixHours,
            .humidityRoseOverThreeHours, .humidityRoseOverSixHours, .pressureFellAsAirCooledAndDampened
        ]
        let expectedLowHours = [15, 15]
        let expectedLowLevels = troughs.reversed() as [Double]
        let expectedNearMissHour = Date(timeIntervalSince1970: Double(partial) * 3_600)
        let expectedMatched: [HourMatchedEvent] = [
            .temperatureDroppedOverThreeHours, .temperatureDroppedOverSixHours, .humidityRoseOverThreeHours, .humidityRoseOverSixHours
        ]
        let expectedMissed: [HourMatchedEvent] = [.pressureFellOverTwelveHours, .pressureLow, .pressureFellAsAirCooledAndDampened]

        let actual = try #require(try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_797_809_400)
        ).weatherAround)

        #expect(actual.episodes.map(\.start) == starts)
        #expect(actual.summary.episodes == 2)
        #expect(actual.summary.changes.map(\.event) == expectedShared)
        #expect(actual.summary.changes.allSatisfy { $0.episodes == 2 })
        // The pressure's fall over 12 hours crosses 3 hPa only after the logged hours, within the 8
        // hours after.
        #expect(actual.episodes.allSatisfy { $0.after.contains { $0.event == .pressureFellOverTwelveHours } })
        #expect(actual.episodes.map { $0.low?.hoursToLow } == expectedLowHours)
        #expect(zip(actual.episodes.compactMap { $0.low?.lowLevel }, expectedLowLevels).allSatisfy { abs($0 - $1) < 1e-9 })
        #expect(actual.episodes.allSatisfy { $0.low?.isLowestOfWeek == true && $0.low?.isComplete == true })
        #expect(actual.summary.low?.episodes == 2)
        #expect(actual.summary.low?.typicalHours == 15)
        #expect(actual.summary.low?.lowestOfWeek == 2)
        #expect(actual.summary.nearMiss.map { Calendar(identifier: .gregorian).dateComponents(in: .gmt, from: $0.hour).day } == 12)
        #expect(actual.summary.nearMiss?.hour == expectedNearMissHour)
        #expect(actual.summary.nearMiss?.matched == expectedMatched)
        #expect(actual.summary.nearMiss?.missed == expectedMissed)
        #expect(actual.summary.nearMiss?.matchedLow == false)
        #expect(actual.summary.nearMiss?.low?.lowLevel == 1_014)
        #expect(actual.summary.nearMiss?.fellBefore == true)
        // The seven hour-matched events and the six of the early look's the history answers.
        #expect(actual.summary.checked == 13)
    }
}
