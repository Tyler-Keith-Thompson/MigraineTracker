import BarometerService
import Foundation
import Testing
@testable import PressureTrend

// Pressures are in hectopascals with few enough fractional digits that their differences are exact
// doubles, so the changes are pinned exactly. The newest reading is at an hour's start, as the
// weather source's are, and the forecast's hours follow it.
@Suite
struct PressureOutlookTests {
    @Test func aForecastFallingToItsLowestTomorrowEveningIsFallingByThatMuchThen() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_016.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(pressure: Measurement(value: 1_015.5, unit: .hectopascals), timestamp: now.addingTimeInterval(3_600), source: .forecast),
            PressureReading(
                pressure: Measurement(value: 1_012.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(12 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_009.25, unit: .hectopascals),
                timestamp: now.addingTimeInterval(20 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_010.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(24 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 6.75, unit: .hectopascals), time: now.addingTimeInterval(20 * 3_600))
        )

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func aForecastRisingToItsHighestIsRisingByThatMuchThen() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_004.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_006.5, unit: .hectopascals),
                timestamp: now.addingTimeInterval(6 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_008.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(9 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_007.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(15 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.rising(
            PressureOutlook.Change(size: Measurement(value: 4.0, unit: .hectopascals), time: now.addingTimeInterval(9 * 3_600))
        )

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func aFallLargerThanTheRiseIsTheChangeEvenWhenTheRiseComesFirst() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_010.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_013.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(4 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_006.5, unit: .hectopascals),
                timestamp: now.addingTimeInterval(18 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 3.5, unit: .hectopascals), time: now.addingTimeInterval(18 * 3_600))
        )

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func ofARiseAndAFallEquallyFarTheEarlierIsTheChange() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_010.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_007.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(16 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_013.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(5 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.rising(
            PressureOutlook.Change(size: Measurement(value: 3.0, unit: .hectopascals), time: now.addingTimeInterval(5 * 3_600))
        )

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func aForecastWithinTwoHectopascalsThroughTheDayIsSteady() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = (1 ... 24).map { hour in
            PressureReading(
                pressure: Measurement(value: hour.isMultiple(of: 2) ? 1_014.75 : 1_011.25, unit: .hectopascals),
                timestamp: now.addingTimeInterval(Double(hour) * 3_600),
                source: .forecast
            )
        }
        let expected = PressureOutlook.steady

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func aChangeOfExactlyTwoHectopascalsIsNotSteady() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_011.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(8 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_012.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(24 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 2.0, unit: .hectopascals), time: now.addingTimeInterval(8 * 3_600))
        )

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func aChangeJustUnderTwoHectopascalsIsSteady() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: (1_011.0).nextUp, unit: .hectopascals),
                timestamp: now.addingTimeInterval(8 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_012.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(24 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.steady

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func anEmptyForecastGivesNoOutlook() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast: [PressureReading] = []

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == nil)
    }

    @Test func oneForecastHourThatChangesIsTheChange() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(pressure: Measurement(value: 1_016.5, unit: .hectopascals), timestamp: now.addingTimeInterval(3_600), source: .forecast)
        ]
        let expected = PressureOutlook.rising(
            PressureOutlook.Change(size: Measurement(value: 3.5, unit: .hectopascals), time: now.addingTimeInterval(3_600))
        )

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func oneSteadyForecastHourGivesNoOutlookAsItDoesNotReachTheDaysEnd() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now.addingTimeInterval(3_600), source: .forecast)
        ]

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == nil)
    }

    @Test func aSteadyForecastReachingAnHourBeforeTheDaysEndIsSteady() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                timestamp: now.addingTimeInterval(23 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.steady

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func aSteadyForecastStoppingJustShortOfAnHourBeforeTheDaysEndGivesNoOutlook() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                timestamp: now.addingTimeInterval(23 * 3_600 - 1),
                source: .forecast
            )
        ]

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == nil)
    }

    @Test func aForecastHourExactlyTwentyFourHoursOnCounts() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_008.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(24 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 5.0, unit: .hectopascals), time: now.addingTimeInterval(24 * 3_600))
        )

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func aForecastHourPastTwentyFourHoursDoesNotCount() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                timestamp: now.addingTimeInterval(24 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(24 * 3_600 + 1),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.steady

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func aForecastHourAtTheNewestReadingsOwnTimeDoesNotCount() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(pressure: Measurement(value: 1_000.0, unit: .hectopascals), timestamp: now, source: .forecast),
            PressureReading(
                pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                timestamp: now.addingTimeInterval(24 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.steady

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func readingsOfAnotherSourceDoNotCount() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(pressure: Measurement(value: 1_000.0, unit: .hectopascals), timestamp: now.addingTimeInterval(3_600), source: .weather),
            PressureReading(pressure: Measurement(value: 1_030.0, unit: .hectopascals), timestamp: now.addingTimeInterval(7_200), source: .barometer)
        ]

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == nil)
    }

    @Test func pressuresInOtherUnitsAreMeasuredInHectopascals() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 101.3, unit: .kilopascals), timestamp: now, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_008.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(10 * 3_600),
                source: .forecast
            )
        ]
        let expectedSize = 5.0
        let expectedTime = now.addingTimeInterval(10 * 3_600)

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        // 101.3 kPa converts within a rounding of 1013 hPa.
        guard case .falling(let change) = actual else {
            Issue.record("Expected a fall, got \(String(describing: actual))")
            return
        }
        #expect(change.size.unit == .hectopascals)
        #expect(abs(change.size.value - expectedSize) < 1e-9)
        #expect(change.time == expectedTime)
    }

    @Test func forecastReadingsOfOneHourCountAsTheirMedian() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let hour = now.addingTimeInterval(5 * 3_600)
        let forecast = [
            PressureReading(pressure: Measurement(value: 1_000.0, unit: .hectopascals), timestamp: hour, source: .forecast),
            PressureReading(pressure: Measurement(value: 1_009.0, unit: .hectopascals), timestamp: hour, source: .forecast),
            PressureReading(pressure: Measurement(value: 1_010.0, unit: .hectopascals), timestamp: hour, source: .forecast)
        ]
        let expected = PressureOutlook.falling(PressureOutlook.Change(size: Measurement(value: 4.0, unit: .hectopascals), time: hour))

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    // The reading at 23:00, the screen at 00:10: the fall to 01:00 is past, the one to 03:00 isn't.
    @Test func aForecastHourBeforeNowDoesNotCountThoughItIsAfterTheReading() {
        let readingTime = Date(timeIntervalSince1970: 1_797_346_800)
        let now = readingTime.addingTimeInterval(70 * 60)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: readingTime, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: readingTime.addingTimeInterval(3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_010.0, unit: .hectopascals),
                timestamp: readingTime.addingTimeInterval(4 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 3.0, unit: .hectopascals), time: readingTime.addingTimeInterval(4 * 3_600))
        )

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    @Test func aForecastHourAtNowDoesNotCount() {
        let readingTime = Date(timeIntervalSince1970: 1_797_346_800)
        let now = readingTime.addingTimeInterval(2 * 3_600)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: readingTime, source: .weather)
        let forecast = [
            PressureReading(pressure: Measurement(value: 1_000.0, unit: .hectopascals), timestamp: now, source: .forecast)
        ]

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == nil)
    }

    // Now is 3 hours after the reading, so the day runs to 27 hours after it.
    @Test func theDayAheadRunsTwentyFourHoursFromNowWhenNowIsAfterTheReading() {
        let readingTime = Date(timeIntervalSince1970: 1_797_346_800)
        let now = readingTime.addingTimeInterval(3 * 3_600)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: readingTime, source: .weather)
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_008.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(24 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(24 * 3_600 + 1),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 5.0, unit: .hectopascals), time: now.addingTimeInterval(24 * 3_600))
        )

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }

    // A device clock an hour behind the reading: the day still starts at the reading.
    @Test func whenNowIsBeforeTheReadingTheDayStartsAtTheReading() {
        let readingTime = Date(timeIntervalSince1970: 1_797_346_800)
        let now = readingTime.addingTimeInterval(-3_600)
        let latest = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: readingTime, source: .weather)
        let forecast = [
            PressureReading(pressure: Measurement(value: 1_000.0, unit: .hectopascals), timestamp: readingTime, source: .forecast),
            PressureReading(
                pressure: Measurement(value: 1_008.0, unit: .hectopascals),
                timestamp: readingTime.addingTimeInterval(24 * 3_600),
                source: .forecast
            ),
            PressureReading(
                pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                timestamp: now.addingTimeInterval(24 * 3_600),
                source: .forecast
            )
        ]
        let expected = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 5.0, unit: .hectopascals), time: readingTime.addingTimeInterval(24 * 3_600))
        )

        let actual = PressureOutlook(from: latest, now: now, forecast: forecast)

        #expect(actual == expected)
    }
}
