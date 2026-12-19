import BarometerService
import CalendarService
import Foundation
import PressureHistory
import Testing
@testable import TrainingSetModule

// The context beyond the weather: the time, the daylight, the travel and the calendar. Each test
// builds its own calendar, so its days don't depend on the machine's time zone.
@Suite
struct TrainingSetContextTests {
    // 2026-12-14 15:00 UTC is 10:00 on a Monday in New York.
    @Test func theTimeFeaturesAreTheHourAndWeekdayOnTheirCircles() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        calendar.locale = Locale(identifier: "en_US")
        let hour = Date(timeIntervalSince1970: 1_797_260_400)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: hour,
            source: .weather
        ))]
        let expected = TrainingExample.TimeFeatures(
            hourSine: sin(2 * .pi * 10 / 24),
            hourCosine: cos(2 * .pi * 10 / 24),
            weekdaySine: sin(2 * .pi / 7),
            weekdayCosine: cos(2 * .pi / 7),
            isWeekend: false,
            isHoliday: nil
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), calendar: calendar)

        let actual = try #require(sut.examples.first?.features.time)
        #expect(actual == expected)
    }

    // 05:00 UTC on 2026-12-19 is midnight of a Saturday in New York.
    @Test func midnightOfASaturdayIsAtTheCirclesStartAndAWeekend() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        calendar.locale = Locale(identifier: "en_US")
        let hour = Date(timeIntervalSince1970: 1_797_656_400)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: hour,
            source: .weather
        ))]
        let expected = TrainingExample.TimeFeatures(
            hourSine: 0,
            hourCosine: 1,
            weekdaySine: sin(2 * .pi * 6 / 7),
            weekdayCosine: cos(2 * .pi * 6 / 7),
            isWeekend: true,
            isHoliday: false
        )

        let sut = try TrainingSet(
            entries: entries,
            migraineStarts: [],
            hours: hour ..< hour.addingTimeInterval(1),
            calendar: calendar,
            holidays: .unitedStatesFederal
        )

        let actual = try #require(sut.examples.first?.features.time)
        #expect(actual == expected)
    }

    // New York springs forward at 07:00 UTC on 2026-03-08: 06:00 UTC is 01:00 and 07:00 is 03:00.
    @Test func theHourOfDayFollowsTheClockAcrossDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let before = Date(timeIntervalSince1970: 1_772_949_600)
        let entries = [0, 1].map { offset in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: before.addingTimeInterval(Double(offset) * 3_600),
                source: .weather
            ))
        }
        let expected: [Double?] = [sin(2 * Double.pi / 24), sin(2 * Double.pi * 3 / 24)]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: before ..< before.addingTimeInterval(7_200), calendar: calendar)

        let actual = sut.examples.map { $0.features.time?.hourSine }
        #expect(actual == expected)
    }

    // Independence Day 2026 is a Saturday, observed the Friday before.
    @Test func aHolidayAndTheDayItIsObservedAreHolidays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        // Noon in New York on July 2, 3, 4 and 6.
        let noons = [1_783_008_000.0, 1_783_094_400, 1_783_180_800, 1_783_353_600].map { Date(timeIntervalSince1970: $0) }
        let entries = noons.map { PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: $0,
            source: .weather
        )) }
        let expected: [Bool?] = [false, true, true, false]

        let sut = try TrainingSet(
            entries: entries,
            migraineStarts: [],
            hours: noons[0] ..< noons[3].addingTimeInterval(1),
            calendar: calendar,
            holidays: .unitedStatesFederal
        )

        let actual = sut.examples.map { $0.features.time?.isHoliday }
        #expect(actual == expected)
    }

    // Denver on the June solstice of 2026: the NOAA calculator gives sunrise 05:32 and sunset 20:31,
    // Mountain Daylight Time, 14 hours 59 minutes of day. At 18:00 UTC, noon there, the sun is up.
    @Test func theDaylightAtDenverOnTheSolsticeIsTheNOAACalculators() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Denver"))
        let noon = Date(timeIntervalSince1970: 1_782_064_800)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: noon,
            source: .weather,
            location: Coordinate(latitude: 39.7392, longitude: -104.9903)
        ))]
        let expectedDayLength = 14 + 59.0 / 60
        let expectedSunrise = 5 + 32.0 / 60
        let expectedSunset = 20 + 31.0 / 60
        // Two minutes.
        let tolerance = 2.0 / 60

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: noon ..< noon.addingTimeInterval(1), calendar: calendar)

        let actual = try #require(sut.examples.first?.features.daylight)
        #expect(abs(actual.dayLengthInHours - expectedDayLength) < tolerance)
        #expect(abs(try #require(actual.sunrise) - expectedSunrise) < tolerance)
        #expect(abs(try #require(actual.sunset) - expectedSunset) < tolerance)
        #expect(actual.isSunUp)
    }

    // 08:00 UTC is 02:00 in Denver.
    @Test func theSunIsDownAtNightAtDenver() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Denver"))
        let night = Date(timeIntervalSince1970: 1_782_028_800)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: night,
            source: .weather,
            location: Coordinate(latitude: 39.7392, longitude: -104.9903)
        ))]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: night ..< night.addingTimeInterval(1), calendar: calendar)

        let actual = try #require(sut.examples.first?.features.daylight)
        #expect(!actual.isSunUp)
    }

    // Tromsø, at 69.65° N, has a polar night at the December solstice and a polar day at the June one.
    @Test func tromsoHasAPolarNightInDecemberAndAPolarDayInJune() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Oslo"))
        let december = Date(timeIntervalSince1970: 1_797_854_400)
        let june = Date(timeIntervalSince1970: 1_782_043_200)
        let entries = [december, june].map { date in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: date,
                source: .weather,
                location: Coordinate(latitude: 69.6492, longitude: 18.9553)
            ))
        }
        let expected = [
            TrainingExample.DaylightFeatures(dayLengthInHours: 24, sunrise: nil, sunset: nil, isSunUp: true),
            TrainingExample.DaylightFeatures(dayLengthInHours: 0, sunrise: nil, sunset: nil, isSunUp: false)
        ]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: june ..< december.addingTimeInterval(1), calendar: calendar)

        let actual = sut.examples.map(\.features.daylight)
        #expect(actual == expected)
    }

    @Test func theSouthPoleHasAPolarNightInJune() throws {
        let june = Date(timeIntervalSince1970: 1_782_043_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: june,
            source: .weather,
            location: Coordinate(latitude: -90, longitude: 0)
        ))]
        let expected = TrainingExample.DaylightFeatures(dayLengthInHours: 0, sunrise: nil, sunset: nil, isSunUp: false)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: june ..< june.addingTimeInterval(1))

        let actual = try #require(sut.examples.first?.features.daylight)
        #expect(actual == expected)
    }

    @Test func anHourWithNoLocationHasNoDaylightAndNoTravel() throws {
        let hour = Date(timeIntervalSince1970: 1_797_260_400)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: hour,
            source: .weather
        ))]
        let expected = TrainingExample.TravelFeatures()

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1))

        let example = try #require(sut.examples.first)
        #expect(example.features.daylight == nil)
        #expect(example.features.travel == expected)
    }

    // New York until hour 0, London from hour 1: the solar time moves 4.925 hours east (London's
    // longitude -0.1278 over 15, less New York's -74.006 over 15). At hour 30 London is all the last
    // day held, but New York is still within the three days.
    @Test func aFlightFromNewYorkToLondonShiftsTheSolarTimeEast() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let newYork = Coordinate(latitude: 40.7128, longitude: -74.006)
        let london = Coordinate(latitude: 51.5072, longitude: -0.1278)
        let entries = (-72 ... 30).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                location: hour <= 0 ? newYork : london
            ))
        }
        let shift = (-0.1278 - -74.006) / 15

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(31 * 3_600))

        let actual = Dictionary(uniqueKeysWithValues: sut.examples.map { (Int($0.hour.timeIntervalSince(midnight) / 3_600), $0.features.travel) })
        #expect(actual[0] == TrainingExample.TravelFeatures(timeZoneShiftOverDay: 0, timeZoneShiftOverThreeDays: 0))
        let arrival = try #require(actual[1])
        #expect(abs(try #require(arrival.timeZoneShiftOverDay) - shift) < 1e-9)
        #expect(abs(try #require(arrival.timeZoneShiftOverThreeDays) - shift) < 1e-9)
        let later = try #require(actual[30])
        #expect(later.timeZoneShiftOverDay == 0)
        #expect(abs(try #require(later.timeZoneShiftOverThreeDays) - shift) < 1e-9)
    }

    // Denver to Chicago moves the sun by 1.16 hours, under the 2 a trip needs.
    @Test func aShiftUnderTwoHoursCountsAsNone() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (-1 ... 0).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                location: hour < 0 ? Coordinate(latitude: 39.7392, longitude: -104.9903) : Coordinate(latitude: 41.8781, longitude: -87.6298)
            ))
        }
        let expected = TrainingExample.TravelFeatures(timeZoneShiftOverDay: 0, timeZoneShiftOverThreeDays: 0)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = try #require(sut.examples.first?.features.travel)
        #expect(actual == expected)
    }

    // 179° E to 179° W is 2 degrees, eight minutes of the sun, not a day; Tokyo to Honolulu crosses
    // the date line too and moves the sun 4.16 hours east; 0° to 180° is half a day, given as 12.
    @Test(arguments: [
        (139.6917, -157.8583, (-157.8583 + 360 - 139.6917) / 15),
        (179.0, -179.0, 0.0),
        (0.0, 180.0, 12.0),
        (0.0, -180.0, 12.0)
    ])
    func theShiftAcrossTheDateLineIsTheShorterWayRound(from: Double, to: Double, expected: Double) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (-1 ... 0).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                location: Coordinate(latitude: 20, longitude: hour < 0 ? from : to)
            ))
        }

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = try #require(sut.examples.first?.features.travel.timeZoneShiftOverDay)
        #expect(abs(actual - expected) < 1e-9)
    }

    // A location at the hour alone, with none in the hours before: nothing to compare with.
    @Test func aLocationWithNoneBeforeItGivesNoShift() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(-25 * 3_600),
                source: .weather
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight,
                source: .weather,
                location: Coordinate(latitude: 51.5072, longitude: -0.1278),
                elevation: Measurement(value: 11, unit: .meters)
            ))
        ]
        let expected = TrainingExample.TravelFeatures()

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = try #require(sut.examples.first?.features.travel)
        #expect(actual == expected)
    }

    // Denver's 1,609 m to 11 m in a day; then a hill of 300 m, under a trip's 500; the barometer's
    // height and one higher than Everest don't count.
    @Test func theElevationChangeIsTheWeatherSourcesHeightOverTheDay() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func reading(_ hour: Int, _ meters: Double, _ source: PressureSource = .weather) -> PressureHistoryEntry {
            .reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: source,
                location: Coordinate(latitude: 40, longitude: -100),
                elevation: Measurement(value: meters, unit: .meters)
            ))
        }
        let entries = [
            reading(-10, 1_609),
            reading(0, 11),
            reading(20, 11),
            reading(30, 311),
            reading(40, 9_500),
            reading(41, 3_000, .barometer),
            reading(41, 311)
        ]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(42 * 3_600))

        let actual = Dictionary(uniqueKeysWithValues: sut.examples.map { (
            Int($0.hour.timeIntervalSince(midnight) / 3_600),
            $0.features.travel.elevationChangeOverDay
        ) })
        #expect(actual[0] == -1_598)
        #expect(actual[30] == 0)
        #expect(actual[40] == .some(nil))
        #expect(actual[41] == 0)
    }

    // Denver's reading from before the source gave heights takes the lowest one a later Denver
    // reading gives, 1,609 m of 1,609 and 1,612, so the flight to London's 11 m counts.
    @Test func aWeatherReadingWithNoHeightTakesTheLowestAnotherAtTheSamePlaceGives() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let denver = Coordinate(latitude: 39.74, longitude: -104.99)
        let london = Coordinate(latitude: 51.51, longitude: -0.13)
        let entries = [
            (-10, denver, nil),
            (0, london, 11.0),
            (5, denver, 1_612.0),
            (6, denver, 1_609.0)
        ].map { (hour: Int, place: Coordinate, meters: Double?) in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                location: place,
                elevation: meters.map { Measurement(value: $0, unit: .meters) }
            ))
        }
        let expected = -1_598.0

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = try #require(sut.examples.first?.features.travel.elevationChangeOverDay)
        #expect(actual == expected)
    }

    // No Denver reading gives a height, and the barometer's at Denver doesn't count: the hours
    // before London's have none to compare with.
    @Test func aWeatherReadingWithNoHeightWhereNoneIsGivenHasNone() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let denver = Coordinate(latitude: 39.74, longitude: -104.99)
        let london = Coordinate(latitude: 51.51, longitude: -0.13)
        let entries = [
            (-10, denver, PressureSource.weather, nil),
            (-9, denver, .barometer, 1_609.0),
            (0, london, .weather, 11.0)
        ].map { (hour: Int, place: Coordinate, source: PressureSource, meters: Double?) in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: source,
                location: place,
                elevation: meters.map { Measurement(value: $0, unit: .meters) }
            ))
        }

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = try #require(sut.examples.first).features.travel.elevationChangeOverDay
        #expect(actual == nil)
    }

    // 500 m below the sea, under the Dead Sea's shore, still counts: 11 m is 511 m up from it; a
    // meter lower is damaged and doesn't.
    @Test(arguments: [(-500.0, 511.0), (-501.0, nil)] as [(Double, Double?)])
    func aHeightDownTo500MetersBelowTheSeaCounts(meters: Double, expected: Double?) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [(-10, meters), (0, 11)].map { hour, height in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                location: Coordinate(latitude: 31.5, longitude: 35.5),
                elevation: Measurement(value: height, unit: .meters)
            ))
        }

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = try #require(sut.examples.first).features.travel.elevationChangeOverDay
        #expect(actual == expected)
    }

    // A height given in feet counts in meters: 5,280 ft is 1,609.344 m.
    @Test func anElevationInAnotherUnitCountsInMeters() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            (-1, Measurement(value: 5_280, unit: UnitLength.feet)),
            (0, Measurement(value: 0, unit: UnitLength.meters))
        ].map { hour, height in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                location: Coordinate(latitude: 40, longitude: -100),
                elevation: height
            ))
        }

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = try #require(sut.examples.first?.features.travel.elevationChangeOverDay)
        #expect(abs(actual - -1_609.344) < 1e-6)
    }

    // A location no place on the Earth has doesn't count.
    @Test(arguments: [Coordinate(latitude: 91, longitude: 0), Coordinate(latitude: 0, longitude: 181), Coordinate(latitude: .nan, longitude: 0)])
    func anImpossibleLocationDoesntCount(location: Coordinate) throws {
        let hour = Date(timeIntervalSince1970: 1_797_260_400)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: hour,
            source: .weather,
            location: location
        ))]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1))

        let actual = try #require(sut.examples.first)
        #expect(actual.features.daylight == nil)
    }

    // 2026-12-14 15:00 UTC is Monday morning in New York: Monday's load and Tuesday's.
    @Test func theScheduleIsTheHoursDayAndTheNext() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let hour = Date(timeIntervalSince1970: 1_797_260_400)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: hour,
            source: .weather
        ))]
        let monday = CalendarDayLoad(bookedHours: 6.5, timedEvents: 4, allDayEvents: 1)
        let tuesday = CalendarDayLoad(bookedHours: 2, timedEvents: 1, allDayEvents: 0)
        let load = CalendarLoad(days: [
            CalendarDay(year: 2026, month: 12, day: 13): .free,
            CalendarDay(year: 2026, month: 12, day: 14): monday,
            CalendarDay(year: 2026, month: 12, day: 15): tuesday
        ])
        let expected = TrainingExample.ScheduleFeatures(today: monday, tomorrow: tuesday)

        let sut = try TrainingSet(
            entries: entries,
            migraineStarts: [],
            hours: hour ..< hour.addingTimeInterval(1),
            calendar: calendar,
            calendarLoad: load
        )

        let actual = try #require(sut.examples.first?.features.schedule)
        #expect(actual == expected)
    }

    @Test func aDayTheCalendarWasntReadForHasNoLoad() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let hour = Date(timeIntervalSince1970: 1_797_260_400)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: hour,
            source: .weather
        ))]
        let monday = CalendarDayLoad(bookedHours: 6.5, timedEvents: 4, allDayEvents: 1)
        let load = CalendarLoad(days: [CalendarDay(year: 2026, month: 12, day: 14): monday])
        let expected = TrainingExample.ScheduleFeatures(today: monday, tomorrow: nil)

        let sut = try TrainingSet(
            entries: entries,
            migraineStarts: [],
            hours: hour ..< hour.addingTimeInterval(1),
            calendar: calendar,
            calendarLoad: load
        )

        let actual = try #require(sut.examples.first?.features.schedule)
        #expect(actual == expected)
    }

    // The person refused the calendar: its features are missing, and every other feature and label
    // is what it would be with it.
    @Test func withoutTheCalendarOnlyTheScheduleIsMissing() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (-30 ... 30).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000 + Double(hour % 7), unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                location: Coordinate(latitude: 40.7128, longitude: -74.006)
            ))
        }
        let load = CalendarLoad(
            events: [CalendarEvent(start: midnight, end: midnight.addingTimeInterval(7_200), isAllDay: false)],
            covering: DateInterval(start: midnight.addingTimeInterval(-2 * 86_400), end: midnight.addingTimeInterval(3 * 86_400)),
            calendar: calendar
        )
        let hours = midnight ..< midnight.addingTimeInterval(31 * 3_600)
        let starts = [midnight.addingTimeInterval(20 * 3_600)]
        let expectedEmpty = TrainingExample.ScheduleFeatures()

        let with = try TrainingSet(
            entries: entries,
            migraineStarts: starts,
            hours: hours,
            calendar: calendar,
            holidays: .unitedStatesFederal,
            calendarLoad: load
        )
        let actual = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours, calendar: calendar, holidays: .unitedStatesFederal)

        #expect(actual.examples.count == with.examples.count)
        #expect(actual.examples.map(\.label) == with.examples.map(\.label))
        #expect(actual.examples.allSatisfy { $0.features.schedule == expectedEmpty })
        #expect(with.examples.allSatisfy { $0.features.schedule.today != nil })
        #expect(actual.examples.map(\.features.withoutSchedule) == with.examples.map(\.features.withoutSchedule))
    }

    // 21:00 on Christmas Eve in New York is already Christmas in UTC: the holiday is the person's
    // day, so that hour isn't one and noon the next day is.
    @Test func aHolidayIsTheDayInThePersonsTimeZone() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let christmasEveNight = Date(timeIntervalSince1970: 1_798_164_000)
        let christmasNoon = Date(timeIntervalSince1970: 1_798_218_000)
        let entries = [christmasEveNight, christmasNoon].map {
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: $0, source: .weather))
        }
        let expected: [Bool?] = [false, true]

        let sut = try TrainingSet(
            entries: entries,
            migraineStarts: [],
            hours: christmasEveNight ..< christmasNoon.addingTimeInterval(1),
            calendar: calendar,
            holidays: .unitedStatesFederal
        )

        let actual = sut.examples.map { $0.features.time?.isHoliday }
        #expect(actual == expected)
    }

    // 21:00 on Monday in New York is 02:00 on Tuesday in UTC: the schedule is Monday's and Tuesday's.
    @Test func theScheduleIsThePersonsDayNotUTCs() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let hour = Date(timeIntervalSince1970: 1_797_303_600)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: hour,
            source: .weather
        ))]
        let monday = CalendarDayLoad(bookedHours: 6.5, timedEvents: 4, allDayEvents: 1)
        let tuesday = CalendarDayLoad(bookedHours: 2, timedEvents: 1, allDayEvents: 0)
        let wednesday = CalendarDayLoad(bookedHours: 9, timedEvents: 7, allDayEvents: 2)
        let load = CalendarLoad(days: [
            CalendarDay(year: 2026, month: 12, day: 14): monday,
            CalendarDay(year: 2026, month: 12, day: 15): tuesday,
            CalendarDay(year: 2026, month: 12, day: 16): wednesday
        ])
        let expected = TrainingExample.ScheduleFeatures(today: monday, tomorrow: tuesday)

        let sut = try TrainingSet(
            entries: entries,
            migraineStarts: [],
            hours: hour ..< hour.addingTimeInterval(1),
            calendar: calendar,
            calendarLoad: load
        )

        let actual = try #require(sut.examples.first?.features.schedule)
        #expect(actual == expected)
    }

    // Anchorage at 03:00 UTC on March 21, 2026 is still the afternoon of March 20 by the sun there,
    // whose day the NOAA calculator gives as 12 hours 15.6 minutes (sunrise 07:59, sunset 20:14
    // AKDT); March 21's is 12 hours 21.4. The sun is up until 04:14 UTC.
    @Test func theDaylightIsOfTheDayBySunAtTheLocationNotUTCs() throws {
        let hour = Date(timeIntervalSince1970: 1_774_062_000)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: hour,
            source: .weather,
            location: Coordinate(latitude: 61.2181, longitude: -149.9003)
        ))]
        let expectedHours = 735.6 / 60

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1))

        let actual = try #require(sut.examples.first?.features.daylight)
        #expect(abs(actual.dayLengthInHours - expectedHours) < 1.0 / 60)
        #expect(actual.isSunUp)
    }

    // The sun is up from the moment it rises until the moment it sets, that moment not included.
    @Test func theSunIsUpAtSunriseAndDownAtSunset() throws {
        let day = SolarDay(utcDay: Date(timeIntervalSince1970: 1_773_964_800), latitude: 61.2181, longitude: -149.9003)
        guard case .risesAndSets(let sunrise, let sunset) = day.course else {
            Issue.record("The sun rises and sets at Anchorage in March")
            return
        }
        let expected = [true, true, false]

        let actual = [day.isSunUp(at: sunrise), day.isSunUp(at: sunset.addingTimeInterval(-1)), day.isSunUp(at: sunset)]

        #expect(actual == expected)
    }

    // 30 degrees of longitude is 2 hours of the sun, and 500 m the smallest climb: each counts as
    // it is.
    @Test func aShiftOfTwoHoursAndAClimbOf500MetresCount() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [(-1, 0.0, 1_000.0), (0, 30, 1_500)].map { hour, longitude, meters in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                location: Coordinate(latitude: 40, longitude: longitude),
                elevation: Measurement(value: meters, unit: .meters)
            ))
        }
        let expected = TrainingExample.TravelFeatures(timeZoneShiftOverDay: 2, timeZoneShiftOverThreeDays: 2, elevationChangeOverDay: 500)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = try #require(sut.examples.first?.features.travel)
        #expect(actual == expected)
    }

    // Ten hours before, the sun stood 3 hours later (45° E) and the ground 600 m lower; five hours
    // before, 3 hours earlier (45° W) and 600 m higher: of two changes as wide, the nearer counts.
    @Test func ofTwoChangesAsWideTheNearerCounts() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [(-10, 45.0, 900.0), (-5, -45, 2_100), (0, 0, 1_500)].map { hour, longitude, meters in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                location: Coordinate(latitude: 40, longitude: longitude),
                elevation: Measurement(value: meters, unit: .meters)
            ))
        }
        let expected = TrainingExample.TravelFeatures(timeZoneShiftOverDay: 3, timeZoneShiftOverThreeDays: 3, elevationChangeOverDay: -600)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = try #require(sut.examples.first?.features.travel)
        #expect(actual == expected)
    }

    // Two readings in the half hour before midnight, at 0° and then at 45° E: the later one is
    // where the person is, 3 hours of the sun from 0° three hours before.
    @Test func ofAnHoursLocationsTheLatestCounts() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [(-3 * 3_600.0, 0.0), (-20 * 60, 0), (-5 * 60, 45)].map { seconds, longitude in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(seconds),
                source: .weather,
                location: Coordinate(latitude: 40, longitude: longitude)
            ))
        }
        let expectedShift: Double? = 3

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = sut.examples.first?.features.travel.timeZoneShiftOverDay
        #expect(actual == expectedShift)
    }

    // The same hour as the test before, its latest location a forecast's, 45 degrees east: a
    // forecast says nothing of where the person was, so the measured readings' place counts alone.
    @Test func aForecastsLocationIsNotWhereThePersonWas() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let measured = [-3 * 3_600.0, -20 * 60].map { seconds in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(seconds),
                source: .weather,
                location: Coordinate(latitude: 40, longitude: 0)
            ))
        }
        let forecast = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(-5 * 60),
            source: .forecast,
            location: Coordinate(latitude: 40, longitude: 45)
        ))
        let entries = measured + [forecast]
        let expectedShift: Double? = 0

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(1))

        let actual = sut.examples.first?.features.travel.timeZoneShiftOverDay
        #expect(actual == expectedShift)
    }
}

extension TrainingExample.Features {
    /// Every feature but the schedule's.
    fileprivate var withoutSchedule: TrainingExample.Features {
        TrainingExample.Features(
            weather: weather,
            barometer: barometer,
            conditions: conditions,
            airQuality: airQuality,
            time: time,
            daylight: daylight,
            travel: travel
        )
    }
}
