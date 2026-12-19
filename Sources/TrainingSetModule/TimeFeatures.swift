import CalendarService
import Foundation

extension TrainingExample {
    // Cyclic, a sine and a cosine each, so 23:00 sits beside midnight and Saturday beside Sunday,
    // as a single number running 0 to 23 or 0 to 6 wouldn't have them.
    /// Where an hour falls in the person's day and week: its time of day and day of the week as
    /// points on a circle, whether it is a weekend, and whether it is a public holiday.
    public struct TimeFeatures: Hashable, Sendable {
        /// The sine of the time of day's angle, a whole day the full circle, midnight at 0.
        public let hourSine: Double
        /// The cosine of the time of day's angle.
        public let hourCosine: Double
        /// The sine of the day of the week's angle, a week the full circle, Sunday at 0.
        public let weekdaySine: Double
        /// The cosine of the day of the week's angle.
        public let weekdayCosine: Double
        /// Whether the day is a weekend day where the person is.
        public let isWeekend: Bool
        /// Whether the day is a public holiday, or one observed, where the person is; `nil` where the
        /// app doesn't know the holidays.
        public let isHoliday: Bool?

        /// The time features, as given.
        ///
        /// - Parameters:
        ///   - hourSine: The sine of the time of day's angle.
        ///   - hourCosine: The cosine of the time of day's angle.
        ///   - weekdaySine: The sine of the day of the week's angle.
        ///   - weekdayCosine: The cosine of the day of the week's angle.
        ///   - isWeekend: Whether the day is a weekend day.
        ///   - isHoliday: Whether the day is a public holiday, or `nil`.
        public init(hourSine: Double, hourCosine: Double, weekdaySine: Double, weekdayCosine: Double, isWeekend: Bool, isHoliday: Bool?) {
            self.hourSine = hourSine
            self.hourCosine = hourCosine
            self.weekdaySine = weekdaySine
            self.weekdayCosine = weekdayCosine
            self.isWeekend = isWeekend
            self.isHoliday = isHoliday
        }

        /// The features of `date` in `calendar`, with `holidays` if the app knows them.
        init(_ date: Date, in calendar: Calendar, holidays: PublicHolidays?) {
            let parts = calendar.dateComponents([.hour, .minute, .weekday], from: date)
            let hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
            let hourAngle = 2 * Double.pi * hour / 24
            let weekdayAngle = 2 * Double.pi * Double((parts.weekday ?? 1) - 1) / 7
            self.init(
                hourSine: sin(hourAngle),
                hourCosine: cos(hourAngle),
                weekdaySine: sin(weekdayAngle),
                weekdayCosine: cos(weekdayAngle),
                isWeekend: calendar.isDateInWeekend(date),
                isHoliday: holidays.map { $0.contains(CalendarDay(date, in: calendar)) }
            )
        }
    }
}
