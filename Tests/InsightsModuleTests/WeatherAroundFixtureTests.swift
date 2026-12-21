// The weather around the latest episodes over a synthetic month shaped like the one the owner sent
// (numbers made up, in GMT), from Nov 20 to 23:00 on Dec 20. Every night the temperature drops
// 11 °C from 20 °C over 18:00 to midnight and the humidity rises 30 points from 50%, both holding
// until 06:00 and back by noon, so a cold, damp night is the person's ordinary one. The pressure
// holds at 1,016 hPa but around two migraines, logged at 22:20 on Dec 14 and 22:10 on Dec 19: from
// 18 hours before each it falls to 1,013.5 at the logged hour, then keeps falling for 15 more hours,
// to 1,003.7 and 1,004.4, and climbs back over 48. On Dec 17 it falls 2 hPa over the 12 hours to
// 21:00 and climbs back over 12. Each test is self-contained.

import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: the weather around the latest episodes, a month like the owner's", .timeLimit(.minutes(1)))
struct WeatherAroundFixtureTests {
    // Both migraines share the pressure's fall, the night's cooling and its dampening, all three
    // within the same 6 hours, and the pressure kept falling 15 hours after each to the lowest of its
    // week. Logging from Nov 21 (a headache then), the ordinary nights say the cooling and the
    // dampening are common and the fall rare. Logging from the first migraine, no night before it is
    // ordinary and too few after it are to rate anything, but the same is shared. Dec 17 is the
    // nearest ordinary night that cooled and dampened as far without the pressure's fall either way.
    @Test(arguments: [(1_795_221_000.0, true), (1_797_286_800, false)])
    func aMonthLikeTheOwnersSharesTheCoolingTheDampeningAndTheFallToTheWeeksLow(loggingStart: Double, rated: Bool) throws {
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
        let expectedShared: [WeatherChange] = [.pressureFell, .temperatureFell, .humidityRose]
        let expectedNearMissHour = Date(timeIntervalSince1970: Double(partial + 1) * 3_600)
        let expectedMatched: [WeatherChange] = [.temperatureFell, .humidityRose]
        let expectedMissed: [WeatherChange] = [.pressureFell]

        let actual = try #require(try Insights(
            examples: examples,
            episodes: starts.map { MigraineEntry(start: $0) },
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_797_809_400),
            loggingStart: Date(timeIntervalSince1970: loggingStart)
        ).weatherAround)
        let summary = actual.summary
        let temperature = summary.changes.first { $0.change == .temperatureFell }
        let humidity = summary.changes.first { $0.change == .humidityRose }
        func cards(_ quantity: WeatherQuantity) -> [Double] {
            actual.episodes.compactMap { episode in episode.around.first { $0.quantity == quantity }?.change }
        }
        func isWithinCards(_ shared: SharedChange) -> Bool {
            let figures = cards(shared.change.quantity)
            return figures.min().map { $0 <= shared.typicalSize } == true && figures.max().map { shared.typicalSize <= $0 } == true
        }
        let withinCards = summary.changes.allSatisfy(isWithinCards)

        #expect(actual.episodes.map(\.start) == starts)
        #expect(summary.starts == starts)
        #expect(summary.changes.map(\.change) == expectedShared)
        #expect(summary.changes.allSatisfy { $0.episodes == 2 })
        #expect(temperature?.typicalSize == -11)
        #expect(humidity?.typicalSize == 30)
        #expect(summary.together == 2)
        // Each card reads the summary's window, so each shared change's figure lies within the cards'.
        #expect(cards(.temperature) == [-11, -11])
        #expect(cards(.humidity) == [30, 30])
        #expect(withinCards)
        #expect(temperature?.isCommon == rated)
        #expect(humidity?.isCommon == rated)
        #expect(summary.changes.first?.isRare == rated)
        #expect(summary.changes.allSatisfy { ($0.rate != nil) == rated })
        #expect(summary.low?.episodes == 2)
        #expect(summary.low?.typicalHours == 15)
        #expect(summary.low?.lowestOfWeek == 2)
        #expect(actual.episodes.allSatisfy { $0.low?.isSettled == true })
        #expect(summary.nearMiss?.hour == expectedNearMissHour)
        #expect(summary.nearMiss?.matched == expectedMatched)
        #expect(summary.nearMiss?.missed == expectedMissed)
        #expect(summary.nearMiss?.matchedLow == false)
        #expect(summary.nearMiss?.fellBefore == true)
        // The early look's events the month rates, and the changes rated around the migraines.
        #expect(summary.checked == (rated ? 9 : 0))
    }
}
