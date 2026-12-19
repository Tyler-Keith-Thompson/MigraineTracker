import CalendarService
import Foundation

extension TrainingExample {
    /// How busy the person's calendar is on the hour's day and the day after: the hours booked and
    /// how many events, the all-day ones apart.
    ///
    /// Each day is `nil` when the person hasn't let the app read their calendar, or the calendar
    /// wasn't read for that day.
    public struct ScheduleFeatures: Hashable, Sendable {
        /// The load of the hour's own day.
        public let today: CalendarDayLoad?
        /// The load of the day after it, which the person knows of already.
        public let tomorrow: CalendarDayLoad?

        /// The schedule features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - today: The load of the hour's day.
        ///   - tomorrow: The load of the day after.
        public init(today: CalendarDayLoad? = nil, tomorrow: CalendarDayLoad? = nil) {
            self.today = today
            self.tomorrow = tomorrow
        }

        /// The loads of `date`'s day and the next in `calendar`, from `load`.
        init(_ date: Date, in calendar: Calendar, load: CalendarLoad?) {
            guard let load else {
                self.init()
                return
            }
            let next = calendar.date(byAdding: .day, value: 1, to: date)
            self.init(today: load[CalendarDay(date, in: calendar)], tomorrow: next.flatMap { load[CalendarDay($0, in: calendar)] })
        }
    }
}
