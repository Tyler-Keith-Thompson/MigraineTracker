import DependencyInjection
import Foundation
import Mockable

/// The person's calendar, as this app reads it: the seam over EventKit's `EKEventStore`.
///
/// It gives when each event takes place and whether it fills whole days, and nothing else.
@Mockable
package protocol CalendarEventStore: Sendable {
    /// Whether the person lets the app read their events.
    var access: CalendarAccess { get }

    /// Asks the person, with the system's own alert, to let the app read their events; shows nothing
    /// when they have been asked already.
    ///
    /// - Throws: Whatever EventKit throws when it can't ask.
    func requestAccess() async throws

    /// Every event of every calendar that takes place, at least in part, within `interval`.
    ///
    /// The read blocks a thread of its own, off Swift's cooperative pool, until EventKit answers.
    ///
    /// - Parameter interval: The span to read.
    /// - Returns: The events, in no set order; none when the person hasn't let the app read them.
    func events(in interval: DateInterval) async -> [CalendarEvent]
}

extension Container {
    // Unique: the conformer holds nothing, and makes an EKEventStore for each call.
    /// The calendar the calendar service reads.
    package static let calendarEventStore = Factory { _CalendarEventStore() as CalendarEventStore }
}
