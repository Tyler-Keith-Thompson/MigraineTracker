import Afluent
import DependencyInjection
import Foundation
import Mockable
import os

/// How busy each day of the person's calendar is, read on the device once they allow it.
///
/// Only when each event takes place, and whether it fills whole days, is read; from those come each
/// day's ``CalendarDayLoad``, the hours booked and how many events, and nothing else is kept: never
/// a title, a person, a place, a note or a calendar's name. Nothing leaves the device.
///
/// The person is asked only when they choose to let the app read their calendar. Until they allow
/// it, and after they refuse, there is no load to read, and the app works the same without it.
@Mockable
public protocol CalendarService: Sendable {
    /// Whether the person lets the app read their calendar.
    var access: CalendarAccess { get }

    /// Asks the person to let the app read their calendar, as work that runs when it is executed.
    /// The system asks only the first time; after that this gives their answer.
    ///
    /// - Returns: Work that yields the access once the person answered, and never throws but
    ///   `CancellationError`.
    func requestAccess() -> any AsynchronousUnitOfWork<CalendarAccess>

    /// The load of each day `interval` touches in `calendar`, as work that runs when it is executed.
    ///
    /// - Parameters:
    ///   - interval: The span to read; each day it touches, whole, gets a load.
    ///   - calendar: The calendar and time zone the days are counted in.
    /// - Returns: Work that yields the load, or `nil` when the person hasn't let the app read their
    ///   calendar or turned its use off (``CalendarUsePreference``), and never throws but
    ///   `CancellationError`.
    func load(in interval: DateInterval, calendar: Calendar) -> any AsynchronousUnitOfWork<CalendarLoad?>
}

struct _CalendarService: CalendarService {
    private static let logger = Logger(subsystem: "CalendarService", category: "CalendarService")
    @ConstructorInjected(Container.calendarEventStore) private var store: CalendarEventStore
    @ConstructorInjected(Container.calendarUsePreference) private var use: CalendarUsePreference

    var access: CalendarAccess {
        store.access
    }

    func requestAccess() -> any AsynchronousUnitOfWork<CalendarAccess> {
        let store = store
        return DeferredTask {
            do {
                try await store.requestAccess()
            } catch {
                // The answer is what the store says after asking, so a failure to ask leaves the
                // person where they were.
                Self.logger.notice("Asking for the calendar failed: \(String(describing: error), privacy: .public)")
            }
            return store.access
        }
    }

    func load(in interval: DateInterval, calendar: Calendar) -> any AsynchronousUnitOfWork<CalendarLoad?> {
        let store = store
        let use = use
        return DeferredTask {
            // Read as the work runs rather than as it is built, so a load built before the person
            // turned the calendar off reads nothing once it runs; and before the access, so the
            // store isn't asked anything while it is off.
            guard use.isOn else { return nil }
            guard store.access == .allowed else { return nil }
            // Whole days, so an event early on the first day or late on the last counts toward them.
            let days = DateInterval(start: calendar.startOfDay(for: interval.start), end: Self.endOfDay(holding: interval, in: calendar))
            // A month at a time, so a cancelled load stops within a month's read rather than after
            // the whole span's. Each month's load covers its own days alone, which meet at
            // midnight, so an event the edge cuts is clipped to each side's days and counted once
            // a day.
            var loads: [CalendarDay: CalendarDayLoad] = [:]
            for month in Self.months(of: days, in: calendar) {
                try Task.checkCancellation()
                let events = await store.events(in: month)
                loads.merge(CalendarLoad(events: events, covering: month, calendar: calendar).days) { _, later in later }
            }
            return CalendarLoad(days: loads)
        }
    }

    /// `days`, whole days from midnight to midnight in `calendar`, split into spans of a month at
    /// most, each starting at a midnight, oldest first.
    private static func months(of days: DateInterval, in calendar: Calendar) -> [DateInterval] {
        var months: [DateInterval] = []
        var start = days.start
        repeat {
            // A month always ends after it starts; should a calendar ever say otherwise, the rest
            // is read in one go.
            let next = calendar.date(byAdding: .month, value: 1, to: start).map { calendar.startOfDay(for: $0) } ?? days.end
            let end = next > start ? min(next, days.end) : days.end
            months.append(DateInterval(start: start, end: end))
            start = end
        } while start < days.end
        return months
    }

    /// When the last day `interval` touches in `calendar` ends.
    private static func endOfDay(holding interval: DateInterval, in calendar: Calendar) -> Date {
        let last = interval.duration > 0 ? interval.end.addingTimeInterval(-1) : interval.start
        let start = calendar.startOfDay(for: last)
        // A day always ends; should a calendar ever say otherwise, the read stops at the moment
        // asked for.
        return calendar.date(byAdding: .day, value: 1, to: start) ?? interval.end
    }
}

extension Container {
    // Unique: the service holds only the store, which holds nothing, and the switch, cached on its
    // own factory.
    /// The calendar every caller reads how busy each day is from.
    ///
    /// Tests register a `MockCalendarService`, or resolve the real one over a mocked
    /// `calendarEventStore`.
    public static let calendarService = Factory { _CalendarService() as CalendarService }
}
