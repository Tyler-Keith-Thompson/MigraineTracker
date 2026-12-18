import BarometerService
import Foundation
import SeedTrees

// A front of fixed shape and time, with only the noise and the migraines' times drawn from the
// seed: every seed then shows the same story on the screens (a calm week, then a drop still under
// way at its end, with a migraine as it starts), so a screen checked by hand looks the same each
// time, and the tests can pin the drop exactly. The drop ends the week rather than sitting mid-week
// so the home screen, which reads the newest readings, shows the pressure falling and the day's
// fall past the high-risk line. Rejected: a random walk, whose drops land anywhere or nowhere.
/// A synthetic week of pressure and migraines for trying the app's screens: the weather source's
/// sea-level pressure every hour, falling sharply over the last 12, the phone barometer's once a
/// minute over the last three hours, and three migraines, one of them as the drop starts.
///
/// The week is the 168 whole hours of UTC up to `end`, the hour `end` falls in included. The weather
/// source's pressure stands near 1015 hPa and rises and falls 0.8 hPa twice a day, as the
/// atmospheric tide does. Twelve hours before the week's newest hour it starts to drop, 10 hPa by
/// that hour and on at the same rate after it: a front's drop still under way as the week ends, well
/// past the 6 hPa in 24 hours that counts as high risk. The barometer reads that pressure 12 hPa
/// lower, as a phone about 100 m above sea level does. Each reading carries a little noise, drawn
/// from the seed: up to 0.25 hPa either way for the weather, 0.05 hPa for the barometer.
///
/// The migraines start early in the week, midweek, and within three hours of the drop's start, each
/// at a whole minute of the week the seed picks.
///
/// Each weather reading carries ``/BarometerService/WeatherConditions`` and
/// ``/BarometerService/AirQuality`` with no values: the week draws only the pressure, and with both
/// the weather fill counts its hours as held rather than asking the sources for them again.
///
/// The same `end` and seed give the same week. The readings keep the history's bounds: one a whole
/// hour from the weather source, one a whole minute from the barometer, none after `end`.
///
/// ```swift
/// let week = SampleWeek(endingAt: .now, seed: 1)
/// // week.weather.count == 168, week.barometer.count == 180, week.migraineStarts.count == 3
/// ```
public struct SampleWeek: Hashable, Sendable {
    /// The weather source's readings, one at each whole hour of the week, oldest first.
    public let weather: [PressureReading]
    /// The barometer's readings, one at each whole minute of the last three hours, oldest first.
    public let barometer: [PressureReading]
    /// When each migraine started, earliest first.
    public let migraineStarts: [Date]
    /// The week's last 12 hours, which the weather source's pressure drops 10 hPa over, ending at its
    /// newest hour.
    public let drop: DateInterval

    /// Every reading of the week, the weather source's then the barometer's.
    public var readings: [PressureReading] {
        weather + barometer
    }

    /// The week of whole hours up to `end`, its noise and migraines drawn from `seed`.
    ///
    /// - Parameters:
    ///   - end: The moment the week ends at; its hour is the week's last, and its minute the
    ///     barometer's last.
    ///   - seed: What the noise and the migraines' times are drawn from.
    /// - Complexity: O(1): the week always holds 168 weather readings, 180 barometer readings and 3
    ///   migraines.
    public init(endingAt end: Date, seed: UInt64) {
        let seeds = SeedTree(seed)
        let start = Self.wholeHour(of: end).addingTimeInterval(-Double(Self.hours - 1) * Self.secondsPerHour)
        weather = (0 ..< Self.hours).map { hour in
            PressureReading(
                pressure: .hectopascals(Self.level(atHour: Double(hour)) + seeds["weather", hour].uniform(in: Self.weatherNoise)),
                timestamp: start.addingTimeInterval(Double(hour) * Self.secondsPerHour),
                source: .weather,
                conditions: WeatherConditions(),
                airQuality: AirQuality()
            )
        }
        let lastMinute = Self.wholeMinute(of: end)
        barometer = (0 ..< Self.barometerMinutes).map { minute in
            let timestamp = lastMinute.addingTimeInterval(-Double(Self.barometerMinutes - 1 - minute) * Self.secondsPerMinute)
            let hour = timestamp.timeIntervalSince(start) / Self.secondsPerHour
            return PressureReading(
                pressure: .hectopascals(
                    Self.level(atHour: hour) - Self.altitudeOffset + seeds["barometer", minute].uniform(in: Self.barometerNoise)
                ),
                timestamp: timestamp,
                source: .barometer
            )
        }
        drop = DateInterval(
            start: start.addingTimeInterval(Self.dropStartHour * Self.secondsPerHour),
            duration: Self.dropHours * Self.secondsPerHour
        )
        migraineStarts = Self.migraineMinutes.map { name, minutes in
            start.addingTimeInterval(Double(seeds["migraine", name].integer(in: minutes)) * Self.secondsPerMinute)
        }
    }
}

extension SampleWeek {
    /// The hours in a week: 168.
    static let hours = 168
    /// The minutes the barometer reads over, up to the week's end: three hours.
    static let barometerMinutes = 180
    /// The sea-level pressure the week stands near, in hectopascals.
    static let baseline = 1_015.0
    /// How far the atmospheric tide moves the pressure either way, in hectopascals.
    static let tideAmplitude = 0.8
    /// How long the drop takes up to the week's newest hour, in hours.
    static let dropHours = 12.0
    /// The hour of the week the drop starts at, counted from 0: twelve hours before the newest.
    static let dropStartHour = Double(hours - 1) - dropHours
    /// How far the pressure drops by the week's newest hour, in hectopascals.
    static let dropDepth = 10.0
    /// How much lower the barometer reads than the sea-level pressure, in hectopascals: about 100 m
    /// above the sea.
    static let altitudeOffset = 12.0
    /// The noise on each weather reading, in hectopascals.
    static let weatherNoise = -0.25 ..< 0.25
    /// The noise on each barometer reading, in hectopascals.
    static let barometerNoise = -0.05 ..< 0.05
    // Named rather than numbered, so each migraine's time comes from a seed of its own: adding one
    // moves none of the others.
    /// The minutes of the week each migraine may start in, from the week's first hour: early in the
    /// week, midweek, and within three hours of the drop's start, all before the barometer's hours.
    static let migraineMinutes: KeyValuePairs = [
        "early": 6 * 60 ..< 66 * 60,
        "midweek": 80 * 60 ..< 130 * 60,
        "drop": 152 * 60 ..< 158 * 60
    ]

    static let secondsPerHour = 3_600.0
    static let secondsPerMinute = 60.0

    /// The weather source's pressure, without noise, `hour` hours after the week's first, in
    /// hectopascals.
    static func level(atHour hour: Double) -> Double {
        baseline + tideAmplitude * sin(2 * .pi * hour / 12) + front(atHour: hour)
    }

    /// How far the front has moved the pressure `hour` hours after the week's first, in
    /// hectopascals: nothing before the drop, then down `dropDepth` every `dropHours`, on past the
    /// week's newest hour.
    static func front(atHour hour: Double) -> Double {
        let sinceDrop = hour - dropStartHour
        if sinceDrop < 0 {
            return 0
        }
        return -dropDepth * sinceDrop / dropHours
    }

    // Arithmetic on the seconds as a double rather than an integer hour, so no date, however far
    // off or not a number, traps.
    /// The start of the whole hour of UTC `date` falls in.
    static func wholeHour(of date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / secondsPerHour).rounded(.down) * secondsPerHour)
    }

    /// The start of the whole minute `date` falls in.
    static func wholeMinute(of date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / secondsPerMinute).rounded(.down) * secondsPerMinute)
    }
}

extension Measurement<UnitPressure> {
    /// `value` hectopascals.
    fileprivate static func hectopascals(_ value: Double) -> Self {
        Measurement(value: value, unit: .hectopascals)
    }
}
