import Foundation
import Testing
import WeatherHistory

// 1_797_206_400 is 2026-12-14T00:00Z, the start of a GMT hour.
@Suite
struct WeatherGapsTests {
    // 09:00 to 12:00 holds the hours from 09:00, 10:00, 11:00 and 12:00; a reading at 10:15 holds
    // 10:00's.
    @Test func theHoursWithoutAReadingComeBackAsStretchesOfConsecutiveHours() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let window = DateInterval(start: midnight.addingTimeInterval(9 * 3_600), end: midnight.addingTimeInterval(12 * 3_600))
        let held = [midnight.addingTimeInterval(10 * 3_600 + 15 * 60)]
        let expected = [
            DateInterval(start: midnight.addingTimeInterval(9 * 3_600), end: midnight.addingTimeInterval(10 * 3_600)),
            DateInterval(start: midnight.addingTimeInterval(11 * 3_600), end: midnight.addingTimeInterval(13 * 3_600))
        ]

        let actual = WeatherGaps(in: window, holding: held).stretches

        #expect(actual == expected)
    }

    @Test func withNoReadingsTheWholeWindowFromItsFirstHourIsOneStretch() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let window = DateInterval(start: midnight.addingTimeInterval(30 * 60), end: midnight.addingTimeInterval(3 * 3_600 + 30 * 60))
        let expected = [DateInterval(start: midnight.addingTimeInterval(3_600), end: midnight.addingTimeInterval(4 * 3_600))]

        let actual = WeatherGaps(in: window, holding: []).stretches

        #expect(actual == expected)
    }

    @Test func withEveryHourHeldThereAreNoGaps() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let window = DateInterval(start: midnight, end: midnight.addingTimeInterval(2 * 3_600))
        let held = [midnight, midnight.addingTimeInterval(3_600 + 59 * 60), midnight.addingTimeInterval(2 * 3_600)]
        let expected: [DateInterval] = []

        let actual = WeatherGaps(in: window, holding: held).stretches

        #expect(actual == expected)
    }

    @Test func aWindowInsideAnHourHoldsNoHourAndHasNoGaps() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let window = DateInterval(start: midnight.addingTimeInterval(10 * 60), end: midnight.addingTimeInterval(50 * 60))
        let expected: [DateInterval] = []

        let actual = WeatherGaps(in: window, holding: []).stretches

        #expect(actual == expected)
    }

    @Test func anEmptyWindowAtTheStartOfAnHourHoldsThatOneHour() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let window = DateInterval(start: midnight, duration: 0)
        let expected = [DateInterval(start: midnight, end: midnight.addingTimeInterval(3_600))]

        let actual = WeatherGaps(in: window, holding: []).stretches

        #expect(actual == expected)
    }

    @Test func readingsOutsideTheWindowChangeNothing() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let window = DateInterval(start: midnight, end: midnight.addingTimeInterval(2 * 3_600))
        let held = [midnight.addingTimeInterval(-3_600), midnight.addingTimeInterval(3 * 3_600)]
        let expected = [DateInterval(start: midnight, end: midnight.addingTimeInterval(3 * 3_600))]

        let actual = WeatherGaps(in: window, holding: held).stretches

        #expect(actual == expected)
    }

    // The last second of 01:00's hour holds it; the first of 02:00's holds that one.
    @Test func aReadingHoldsTheHourItWasTakenInToItsLastSecond() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let window = DateInterval(start: midnight, end: midnight.addingTimeInterval(3 * 3_600))
        let held = [midnight.addingTimeInterval(2 * 3_600 - 1), midnight.addingTimeInterval(2 * 3_600)]
        let expected = [
            DateInterval(start: midnight, end: midnight.addingTimeInterval(3_600)),
            DateInterval(start: midnight.addingTimeInterval(3 * 3_600), end: midnight.addingTimeInterval(4 * 3_600))
        ]

        let actual = WeatherGaps(in: window, holding: held).stretches

        #expect(actual == expected)
    }

    @Test func aMissingHourIsInTheGapsFromItsStartToItsLastSecond() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let window = DateInterval(start: midnight, end: midnight.addingTimeInterval(2 * 3_600))
        let sut = WeatherGaps(in: window, holding: [midnight.addingTimeInterval(3_600)])

        #expect(sut.contains(midnight))
        #expect(sut.contains(midnight.addingTimeInterval(3_599)))
        #expect(!sut.contains(midnight.addingTimeInterval(3_600)))
        #expect(!sut.contains(midnight.addingTimeInterval(2 * 3_600 - 1)))
        #expect(sut.contains(midnight.addingTimeInterval(2 * 3_600)))
        #expect(sut.contains(midnight.addingTimeInterval(3 * 3_600 - 1)))
        #expect(!sut.contains(midnight.addingTimeInterval(3 * 3_600)))
        #expect(!sut.contains(midnight.addingTimeInterval(-1)))
    }

    @Test func noGapsContainNothing() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)

        let sut = WeatherGaps(in: DateInterval(start: midnight.addingTimeInterval(60), duration: 60), holding: [])

        #expect(!sut.contains(midnight))
    }
}
