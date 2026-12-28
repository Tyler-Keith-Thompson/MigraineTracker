import BarometerService
import Foundation
import PressureHistory
import PressureUnits
import Testing
@testable import PressureTimelineModule

// Each test builds its own hours from midnight, 2026-12-16 00:00 UTC: the weather's sea-level pressure
// at every hour, and the barometer some way under it, as a barometer above the sea is. The hours are
// worked by hand: with an offset of 0 the limit is 3 hPa, and it grows by 5 % of the offset.
@Suite(.timeLimit(.minutes(1)))
struct BarometerDeparturesTests {
    // A front takes the weather down 24 hPa over two days, and the barometer 12 hPa under it follows.
    @Test func aBarometerThatFollowsTheWeatherAtAConstantOffsetIsNotNotable() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 48).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let weather = 1_024 - Double(hour) / 2
            return [
                .reading(PressureReading(pressure: Measurement(value: weather, unit: .hectopascals), timestamp: time, source: .weather)),
                // Half past, when the weather is halfway to its next hour.
                .reading(PressureReading(
                    pressure: Measurement(value: weather - 0.25 - 12, unit: .hectopascals), timestamp: time + 1_800, source: .barometer
                ))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(!sut.isNotable)
        #expect(sut.hours.count == 48)
        // The last hour has no next one, so it is held against its start, a quarter of a hectopascal off.
        #expect(sut.hours.dropLast().allSatisfy { abs($0.departure) < 1e-9 })
        #expect(abs((sut.hours.last?.departure ?? 0) + 0.25) < 1e-9)
    }

    // The tide's and the analysis's kind of difference: up to 2 hPa either way, for hours at a time.
    @Test func smallNoiseIsNotNotable() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 72).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let noise = 2 * sin(Double(hour) / 4) + (hour.isMultiple(of: 2) ? 0.4 : -0.4)
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(pressure: Measurement(value: 1_001 + noise, unit: .hectopascals), timestamp: time, source: .barometer))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(!sut.isNotable)
    }

    // 24 hours at one height, and from 10:00 some hours lower: three in a row count, two don't.
    @Test(arguments: [(hours: 3, expected: true), (2, false)])
    func aDepartureCountsOnceItLastsThreeHours(hours: Int, expected: Bool) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 24).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let barometer: Double = (10 ..< 10 + hours).contains(hour) ? 994 : 1_000
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(pressure: Measurement(value: barometer, unit: .hectopascals), timestamp: time, source: .barometer))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(sut.isNotable == expected)
        #expect(sut.hours.filter(\.isLasting).map(\.time) == (expected ? (10 ..< 13).map { midnight + Double($0) * 3_600 } : []))
        #expect(sut.hours[10].departure == -6)
        #expect(sut.hours[10].pressure == 994)
        #expect(sut.hours[9].departure == 0)
    }

    // At the sea 3 hPa counts and 2.9 doesn't; 100 hPa up, 5 % of the offset more: 8 and 7.9.
    @Test(arguments: [
        (offset: 0.0, departure: 3.0, expected: true),
        (0, -3, true),
        (0, 2.9, false),
        (-100, 8, true),
        (-100, -8, true),
        (-100, 7.9, false)
    ])
    func theLimitGrowsWithTheOffset(offset: Double, departure: Double, expected: Bool) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 24).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let barometer = 1_000 + offset + ((10 ..< 15).contains(hour) ? departure : 0)
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(pressure: Measurement(value: barometer, unit: .hectopascals), timestamp: time, source: .barometer))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(sut.isNotable == expected)
    }

    @Test func hoursThatDepartOppositeWaysDontAddUp() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 24).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let barometer: Double = [10: 1_006, 11: 994, 12: 1_006, 13: 994][hour] ?? 1_000
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(pressure: Measurement(value: barometer, unit: .hectopascals), timestamp: time, source: .barometer))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(!sut.isNotable)
    }

    @Test func oneOddReadingIsNotNotable() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 24).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(
                    pressure: Measurement(value: hour == 10 ? 900 : 988, unit: .hectopascals), timestamp: time, source: .barometer
                ))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(!sut.isNotable)
    }

    // The iPad 8 hPa from the iPhone from noon on, as its own calibration or another floor leaves it.
    @Test func aChangeOfDeviceIsNotNotable() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 24).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(
                    pressure: Measurement(value: hour < 12 ? 988 : 980, unit: .hectopascals), timestamp: time, source: .barometer,
                    deviceFamily: hour < 12 ? .iPhone : .iPad
                ))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(!sut.isNotable)
        #expect(sut.hours.count == 24)
        #expect(Set(sut.hours.map(\.stretch)) == [0, 1])
    }

    // An iPad's hour between two of the iPhone's leaves the iPhone's stretch whole.
    @Test func anotherDevicesHourDoesNotCutAStretch() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 40.71, longitude: -74.01)
        let entries = (0 ..< 20).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let isPad = hour.isMultiple(of: 2)
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(
                    pressure: Measurement(value: isPad ? 995 : 988, unit: .hectopascals), timestamp: time, source: .barometer,
                    location: home, deviceFamily: isPad ? .iPad : .iPhone
                ))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(sut.hours.map(\.stretch) == (0 ..< 20).map { $0 % 2 })
        #expect(sut.hours.allSatisfy { $0.departure == 0 })
    }

    // From New York up to Bear Mountain at noon, 60 km away and 25 hPa higher up.
    @Test func aChangeOfPlaceIsNotNotable() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let city = Coordinate(latitude: 40.71, longitude: -74.01)
        let mountain = Coordinate(latitude: 41.31, longitude: -73.99)
        let entries = (0 ..< 24).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let place = hour < 12 ? city : mountain
            return [
                .reading(PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather, location: place
                )),
                .reading(PressureReading(
                    pressure: Measurement(value: hour < 12 ? 999 : 974, unit: .hectopascals), timestamp: time, source: .barometer, location: place
                ))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(!sut.isNotable)
        #expect(sut.hours.count == 24)
    }

    // Closed from 10:00 to 14:00 and 8 hPa lower after. Where the phone was isn't known, so it may have
    // been carried to another height: nothing to compare across the gap.
    @Test func aGapWithNoPlaceKnownStartsAnotherOffset() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 24).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let weather = PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)
            )
            guard !(10 ..< 14).contains(hour) else { return [weather] }
            return [weather, .reading(PressureReading(
                pressure: Measurement(value: hour < 10 ? 988 : 980, unit: .hectopascals), timestamp: time, source: .barometer
            ))]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(!sut.isNotable)
        #expect(sut.hours.count == 20)
        #expect(sut.hours.allSatisfy { $0.departure == 0 })
    }

    // The app opened every third hour at home, where a gap is only a gap; two days in, a local low the
    // hourly weather missed takes the barometer 6 hPa down over four readings.
    @Test func gapsAtOnePlaceKeepOneOffset() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 40.71, longitude: -74.01)
        func entries(low: Double) -> [PressureHistoryEntry] {
            (0 ..< 72).flatMap { hour -> [PressureHistoryEntry] in
                let time = midnight + Double(hour) * 3_600
                let weather = PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather, location: home
                ))
                guard hour.isMultiple(of: 3) else { return [weather] }
                return [weather, .reading(PressureReading(
                    pressure: Measurement(value: (48 ..< 60).contains(hour) ? 988 - low : 988, unit: .hectopascals),
                    timestamp: time, source: .barometer, location: home
                ))]
            }
        }

        let following = BarometerDepartures(entries: entries(low: 0))
        let departing = BarometerDepartures(entries: entries(low: 6))

        #expect(!following.isNotable)
        #expect(departing.isNotable)
        #expect(departing.hours.filter(\.isLasting).map(\.time) == [48, 51, 54, 57].map { midnight + $0 * 3_600 })
    }

    // Three lower readings in a row: a pause of 6 hours between them passes, 7 is too long to say the
    // departure went on.
    @Test(arguments: [(pause: 6, expected: true), (7, false)])
    func departingHoursTooFarApartDontCountInARow(pause: Int, expected: Bool) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 40.71, longitude: -74.01)
        let lower = [20, 21, 21 + pause]
        let read = Array(0 ..< 10) + lower
        let entries = (0 ..< 48).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let weather = PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)
            )
            guard read.contains(hour) else { return [weather] }
            return [weather, .reading(PressureReading(
                pressure: Measurement(value: lower.contains(hour) ? 990 : 1_000, unit: .hectopascals),
                timestamp: time, source: .barometer, location: home
            ))]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(sut.isNotable == expected)
    }

    // Eight shared hours give an offset, seven none, however many hours either source has alone.
    @Test(arguments: [(shared: 8, expected: 8), (7, 0)])
    func tooFewSharedHoursSayNothing(shared: Int, expected: Int) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 20).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: hour >= 17 - shared && hour < 15 ? 990 : 1_000, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600, source: .barometer
            ))
        } + (20 - shared ..< 40).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: midnight + Double(hour) * 3_600, source: .weather
            ))
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(sut.hours.count == expected)
    }

    // The hours of a journey, filled in afterwards for where the person went: 300 km away the weather
    // was 6 hPa lower while the barometer at home stood still. 20 km is near enough to compare.
    @Test(arguments: [(degreesNorth: 2.7, compared: 20), (0.18, 24)])
    func weatherReadForSomewhereElseIsNotCompared(degreesNorth: Double, compared: Int) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 40.71, longitude: -74.01)
        let away = Coordinate(latitude: 40.71 + degreesNorth, longitude: -74.01)
        let entries = (0 ..< 24).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let isAway = (15 ..< 19).contains(hour)
            return [
                .reading(PressureReading(
                    pressure: Measurement(value: isAway ? 994 : 1_000, unit: .hectopascals), timestamp: time, source: .weather,
                    location: isAway ? away : home
                )),
                .reading(PressureReading(
                    pressure: Measurement(value: 988, unit: .hectopascals), timestamp: time, source: .barometer, location: home
                ))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(sut.hours.count == compared)
        #expect(sut.isNotable == (compared == 24))
    }

    // Three weeks: a move upstairs for good halfway, 8 hPa lower, is a new offset a week either side.
    @Test func aLastingChangeBecomesTheOffset() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 504).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(
                    pressure: Measurement(value: hour < 252 ? 1_000 : 992, unit: .hectopascals), timestamp: time, source: .barometer
                ))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(sut.hours.count == 504)
        #expect(!sut.isNotable)
    }

    // An hour summed up, as the history keeps the barometer past 90 days, counts as its readings did.
    @Test func hoursSummedUpAreCompared() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 24).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let pressure = Measurement(value: (10 ..< 14).contains(hour) ? 993.0 : 1_000, unit: UnitPressure.hectopascals)
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)),
                .hourly(HourlyPressure(
                    start: time, mean: pressure, minimum: pressure, maximum: pressure, count: 60, source: .barometer, location: nil
                ))
            ]
        }

        let sut = BarometerDepartures(entries: entries)

        #expect(sut.isNotable)
    }

    @Test func noEntriesOrOneSourceAloneGiveNothing() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let barometer = (0 ..< 24).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: midnight + Double(hour) * 3_600, source: .barometer
            ))
        }

        #expect(BarometerDepartures(entries: []).hours.isEmpty)
        #expect(BarometerDepartures(entries: barometer).hours.isEmpty)
        #expect(!BarometerDepartures(entries: barometer).isNotable)
    }

    // Two days back from hour 47, so hours 24 to 47 are the newest. In the older day 12 hours stand
    // 8 hPa low of 24: 4 on average, over the limit. The same hours at 5 average 2.5, under it.
    @Test(arguments: [(low: 8.0, expected: true), (5, false)])
    func anAverageIsNotableOnlyWhenItStillDeparts(low: Double, expected: Bool) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 48).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(
                    pressure: Measurement(value: (5 ..< 17).contains(hour) ? 1_000 - low : 1_000, unit: .hectopascals),
                    timestamp: time, source: .barometer
                ))
            ]
        }
        let departures = BarometerDepartures(entries: entries)

        let sut = departures.averages(over: 86_400, endingAt: midnight + 47 * 3_600)

        #expect(departures.isNotable)
        #expect(sut == [
            BarometerDepartures.Average(index: 1, pressure: 1_000 - low / 2, departure: -low / 2, isNotable: expected),
            BarometerDepartures.Average(index: 0, pressure: 1_000, departure: 0, isNotable: false)
        ])
    }

    // One reading that day, 20 hPa low: its average is far off, but it is one odd reading.
    @Test func anAverageOfOneOddReadingIsNotNotable() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 40.71, longitude: -74.01)
        let entries = (0 ..< 48).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let weather = PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: .weather)
            )
            guard hour < 24 || hour == 36 else { return [weather] }
            return [weather, .reading(PressureReading(
                pressure: Measurement(value: hour == 36 ? 980 : 1_000, unit: .hectopascals), timestamp: time, source: .barometer, location: home
            ))]
        }

        let sut = BarometerDepartures(entries: entries).averages(over: 86_400, endingAt: midnight + 47 * 3_600)

        #expect(sut.map(\.departure) == [0, -20])
        #expect(sut.allSatisfy { !$0.isNotable })
    }
}
