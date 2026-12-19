// Property tests against naive references: the time features from the zone's offset alone, the
// travel by a scan of every reading for every hour, the holidays by walking each month's days, and
// the day's length by the textbook sunrise equation with Spencer's declination. Each test is self-contained; see
// TrainingSetContextTests.swift and PublicHolidaysTests.swift for the hand-worked cases.

import BarometerService
import CalendarService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
import TrainingSetModule

@Suite
struct TrainingSetContextPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test(.tags(.randomized))
    func theTimeFeaturesAreTheZonesOffsetOnTheirCircles() async throws {
        let zones = try ["America/New_York", "America/Los_Angeles", "Asia/Kolkata", "Pacific/Chatham", "Pacific/Kiritimati", "Pacific/Pago_Pago"]
            .map { try #require(TimeZone(identifier: $0)) }
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let zone = zones[generator.integer(in: 0 ..< zones.count)]
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            calendar.locale = Locale(identifier: "en_US")
            // A whole hour from 2020 to 2030.
            let hour = Date(timeIntervalSince1970: TimeInterval(generator.integer(in: 438_288 ... 525_960)) * 3_600)
            let entries = [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: hour,
                source: .weather
            ))]
            let local = hour.timeIntervalSince1970 + TimeInterval(zone.secondsFromGMT(for: hour))
            let localDay = (local / 86_400).rounded(.down)
            let hourOfDay = (local - localDay * 86_400) / 3_600
            // 1970-01-01 was a Thursday, the fifth day of a week from Sunday.
            let weekday = ((Int(localDay) + 4) % 7 + 7) % 7

            let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), calendar: calendar)

            let actual = try #require(sut.examples.first?.features.time)
            #expect(abs(actual.hourSine - sin(2 * .pi * hourOfDay / 24)) < 1e-9)
            #expect(abs(actual.hourCosine - cos(2 * .pi * hourOfDay / 24)) < 1e-9)
            #expect(abs(actual.weekdaySine - sin(2 * .pi * Double(weekday) / 7)) < 1e-9)
            #expect(abs(actual.weekdayCosine - cos(2 * .pi * Double(weekday) / 7)) < 1e-9)
            #expect(actual.isWeekend == (weekday == 0 || weekday == 6))
            #expect(actual.isHoliday == nil)
        }
    }

    @Test(.tags(.randomized))
    func theTravelIsTheWidestChangeAScanOfEveryReadingFinds() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            // A few places, so trips repeat; hours over five days, some without a location or a
            // height, each reading at its hour or up to an hour before it.
            let places = (0 ..< 4).map { _ in
                (
                    Coordinate(latitude: generator.uniform(in: -60.0 ..< 60.0), longitude: generator.uniform(in: -180.0 ..< 180.0)),
                    generator.uniform(in: -400.0 ..< 4_000.0)
                )
            }
            var readings: [PressureReading] = []
            for hour in -80 ... 40 where generator.bernoulli(0.7) {
                let place = places[generator.integer(in: 0 ..< places.count)]
                let source: PressureSource = generator.bernoulli(0.8) ? .weather : .barometer
                readings.append(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600 - Double(generator.integer(in: 0 ... 59)) * 60),
                    source: source,
                    location: generator.bernoulli(0.85) ? place.0 : nil,
                    elevation: generator.bernoulli(0.85) ? Measurement(value: place.1, unit: .meters) : nil
                ))
            }
            generator.shuffle(&readings)
            let history = readings
            let entries = history.map(PressureHistoryEntry.reading)
            let hours = midnight ..< midnight.addingTimeInterval(41 * 3_600)

            let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

            // Within rounding: the reference subtracts and wraps the longitudes its own way.
            func isClose(_ actual: Double?, _ expected: Double?) -> Bool {
                switch (actual, expected) {
                case (nil, nil): true
                case let (actual?, expected?): abs(actual - expected) < 1e-9
                default: false
                }
            }
            let borrowed = Self.referenceBorrowedHeights(history)
            for example in sut.examples {
                let hour = Int(example.hour.timeIntervalSince1970 / 3_600)
                let travel = example.features.travel
                #expect(isClose(travel.timeZoneShiftOverDay, Self.referenceShift(history, at: hour, over: 24)), "hour \(hour)")
                #expect(isClose(travel.timeZoneShiftOverThreeDays, Self.referenceShift(history, at: hour, over: 72)), "hour \(hour)")
                #expect(isClose(travel.elevationChangeOverDay, Self.referenceElevation(borrowed, at: hour)), "hour \(hour)")
            }
        }
    }

    @Test(.tags(.randomized))
    func theHolidaysAreTheRulesWalkedDayByDay() async throws {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .gmt
        let calendar = gregorian
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            // A day from 2019 to 2035.
            let date = Date(timeIntervalSince1970: TimeInterval(generator.integer(in: 17_897 ... 24_106)) * 86_400)
            let day = CalendarDay(date, in: calendar)
            let expected = Self.referenceHolidays(of: day.year, in: calendar).contains(day)
                || Self.referenceHolidays(of: day.year + 1, in: calendar).contains(day)

            let actual = PublicHolidays.unitedStatesFederal.contains(day)

            #expect(actual == expected, "\(day)")
        }
    }

    @Test(.tags(.randomized))
    func theDaysLengthIsTheSunriseEquationsWithinTenMinutes() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            // Within 60 degrees of the equator, where the sun rises and sets every day.
            let latitude = generator.uniform(in: -60.0 ..< 60.0)
            let longitude = generator.uniform(in: -180.0 ..< 180.0)
            let dayNumber = generator.integer(in: 20_454 ... 20_818)
            let hour = Date(timeIntervalSince1970: TimeInterval(dayNumber) * 86_400 + 12 * 3_600 - longitude / 15 * 3_600)
            let entries = [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: (hour.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600),
                source: .weather,
                location: Coordinate(latitude: latitude, longitude: longitude)
            ))]
            let expected = Self.referenceDayLength(latitude: latitude, daysSince1970: dayNumber)

            let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: Date.distantPast ..< Date.distantFuture)

            let actual = try #require(sut.examples.first?.features.daylight)
            #expect(abs(actual.dayLengthInHours - expected) < 10.0 / 60, "latitude \(latitude), day \(dayNumber)")
            #expect(actual.sunrise != nil && actual.sunset != nil)
        }
    }

    // The latest reading in the half hour up to `hour` with a location, the one furthest south then
    // west of those taken at once, by a scan of every reading.
    private static func referenceLocation(_ readings: [PressureReading], at hour: Int) -> Coordinate? {
        let time = Double(hour) * 3_600
        return readings
            .filter { $0.location != nil && $0.timestamp.timeIntervalSince1970 <= time && time - $0.timestamp.timeIntervalSince1970 <= 1_800 }
            .max {
                ($0.timestamp, -$0.location!.latitude, -$0.location!.longitude)
                    < ($1.timestamp, -$1.location!.latitude, -$1.location!.longitude)
            }?
            .location
    }

    // Each weather reading with a location and no height given the lowest any weather reading at
    // the same location gives, by a scan of every reading for each.
    private static func referenceBorrowedHeights(_ readings: [PressureReading]) -> [PressureReading] {
        readings.map { reading in
            guard reading.source == .weather, reading.elevation == nil, let location = reading.location else { return reading }
            let borrowed = readings
                .filter { $0.source == .weather && $0.location == location }
                .compactMap { $0.elevation?.value }
                .min()
            return PressureReading(
                pressure: reading.pressure,
                timestamp: reading.timestamp,
                source: reading.source,
                location: location,
                elevation: borrowed.map { Measurement(value: $0, unit: .meters) }
            )
        }
    }

    private static func referenceElevationLevel(_ readings: [PressureReading], at hour: Int) -> Double? {
        let time = Double(hour) * 3_600
        return readings
            .filter { $0.source == .weather && $0.location != nil && $0.elevation != nil }
            .filter { $0.timestamp.timeIntervalSince1970 <= time && time - $0.timestamp.timeIntervalSince1970 <= 1_800 }
            .max { ($0.timestamp, -$0.elevation!.value) < ($1.timestamp, -$1.elevation!.value) }?
            .elevation?.value
    }

    private static func referenceShift(_ readings: [PressureReading], at hour: Int, over hours: Int) -> Double? {
        guard let now = referenceLocation(readings, at: hour) else { return nil }
        var widest: Double?
        for earlier in stride(from: hour - 1, through: hour - hours, by: -1) {
            guard let then = referenceLocation(readings, at: earlier) else { continue }
            var shift = (now.longitude - then.longitude) / 15
            while shift > 12 { shift -= 24 }
            while shift <= -12 { shift += 24 }
            if widest.map({ abs(shift) > abs($0) }) ?? true { widest = shift }
        }
        return widest.map { abs($0) < 2 ? 0 : $0 }
    }

    private static func referenceElevation(_ readings: [PressureReading], at hour: Int) -> Double? {
        guard let now = referenceElevationLevel(readings, at: hour) else { return nil }
        var widest: Double?
        for earlier in stride(from: hour - 1, through: hour - 24, by: -1) {
            guard let then = referenceElevationLevel(readings, at: earlier) else { continue }
            let change = now - then
            if widest.map({ abs(change) > abs($0) }) ?? true { widest = change }
        }
        return widest.map { abs($0) < 500 ? 0 : $0 }
    }

    // Each rule by walking the days of its month in the calendar, then the weekend rule for the
    // fixed dates.
    private static func referenceHolidays(of year: Int, in calendar: Calendar) -> [CalendarDay] {
        func days(of month: Int) -> [(CalendarDay, Int)] {
            (1 ... 31).compactMap { day in
                guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                      calendar.component(.month, from: date) == month
                else { return nil }
                return (CalendarDay(year: year, month: month, day: day), calendar.component(.weekday, from: date))
            }
        }
        func nth(_ ordinal: Int, _ weekday: Int, of month: Int) -> CalendarDay {
            days(of: month).filter { $0.1 == weekday }[ordinal - 1].0
        }
        func last(_ weekday: Int, of month: Int) -> CalendarDay {
            days(of: month).filter { $0.1 == weekday }.last!.0
        }
        var fixed = [(1, 1), (7, 4), (11, 11), (12, 25)]
        if year >= 2021 { fixed.append((6, 19)) }
        let observed = fixed.flatMap { month, day -> [CalendarDay] in
            let date = calendar.date(from: DateComponents(year: year, month: month, day: day))!
            let shift = switch calendar.component(.weekday, from: date) {
            case 7: -1
            case 1: 1
            default: 0
            }
            return [CalendarDay(year: year, month: month, day: day), CalendarDay(date.addingTimeInterval(Double(shift) * 86_400), in: calendar)]
        }
        return observed + [nth(3, 2, of: 1), nth(3, 2, of: 2), last(2, of: 5), nth(1, 2, of: 9), nth(2, 2, of: 10), nth(4, 5, of: 11)]
    }

    // The textbook sunrise equation, with the declination from Spencer's Fourier series (1971) of
    // the day of the year rather than from the sun's place, no equation of time, and the same 0.833°
    // for refraction and the sun's edge. Within 60° of the equator it is never more than about six
    // minutes from the NOAA calculator over 2026.
    private static func referenceDayLength(latitude: Double, daysSince1970 day: Int) -> Double {
        // Day 0 of 2026 is 20,454 days after 1970-01-01.
        let angle = 2 * Double.pi / 365 * Double((day - 20_454) % 365)
        let declination = 0.006918 - 0.399912 * cos(angle) + 0.070257 * sin(angle) - 0.006758 * cos(2 * angle)
            + 0.000907 * sin(2 * angle) - 0.002697 * cos(3 * angle) + 0.00148 * sin(3 * angle)
        let phi = latitude * .pi / 180
        let cosine = (sin(-0.833 * .pi / 180) - sin(phi) * sin(declination)) / (cos(phi) * cos(declination))
        return 2 * acos(cosine) * 180 / .pi / 15
    }
}
