import BarometerService
import Foundation

extension TrainingExample {
    /// The daylight at an hour where the person was: how long the sun is up that day, when it rises
    /// and sets by the person's clock, and whether it is up at the hour.
    ///
    /// Worked out on the device from the rough location (by the NOAA solar equations); nothing is asked of a
    /// server.
    public struct DaylightFeatures: Hashable, Sendable {
        /// How long the sun is up on the day, in hours: 24 in a polar day, 0 in a polar night.
        public let dayLengthInHours: Double
        /// When the sun rises, in hours after midnight of its day by the person's clock, or `nil` in a
        /// polar day or night, when it doesn't.
        public let sunrise: Double?
        /// When the sun sets, in hours after midnight of its day by the person's clock, or `nil` in a
        /// polar day or night, when it doesn't.
        public let sunset: Double?
        /// Whether the sun is up at the hour.
        public let isSunUp: Bool

        /// The daylight features, as given.
        ///
        /// - Parameters:
        ///   - dayLengthInHours: How long the sun is up on the day, in hours.
        ///   - sunrise: When the sun rises, in hours after midnight, or `nil`.
        ///   - sunset: When the sun sets, in hours after midnight, or `nil`.
        ///   - isSunUp: Whether the sun is up at the hour.
        public init(dayLengthInHours: Double, sunrise: Double?, sunset: Double?, isSunUp: Bool) {
            self.dayLengthInHours = dayLengthInHours
            self.sunrise = sunrise
            self.sunset = sunset
            self.isSunUp = isSunUp
        }

        /// The daylight at `date` at `location`, its clock times in `calendar`.
        init(at date: Date, location: Coordinate, in calendar: Calendar) {
            let day = SolarDay(
                utcDay: Self.solarDate(of: date, longitude: location.longitude),
                latitude: location.latitude,
                longitude: location.longitude
            )
            let clock: (sunrise: Double?, sunset: Double?)
            switch day.course {
            case .risesAndSets(let sunrise, let sunset):
                clock = (Self.hoursAfterMidnight(of: sunrise, in: calendar), Self.hoursAfterMidnight(of: sunset, in: calendar))
            case .polarDay, .polarNight:
                clock = (nil, nil)
            }
            self.init(dayLengthInHours: day.dayLengthInHours, sunrise: clock.sunrise, sunset: clock.sunset, isSunUp: day.isSunUp(at: date))
        }

        // The place's mean solar time runs ahead of UTC by its longitude's hours, so the solar day an
        // instant falls in is the UTC date of the instant moved on by them.
        /// The start of the UTC date whose solar day at `longitude` holds `date`.
        private static func solarDate(of date: Date, longitude: Double) -> Date {
            let solar = date.timeIntervalSince1970 + longitude / 15 * 3_600
            return Date(timeIntervalSince1970: (solar / 86_400).rounded(.down) * 86_400)
        }

        /// The hours from the midnight before `date` in `calendar` to it.
        private static func hoursAfterMidnight(of date: Date, in calendar: Calendar) -> Double {
            date.timeIntervalSince(calendar.startOfDay(for: date)) / 3_600
        }
    }
}
