import Foundation

// Only the times and whether the event fills whole days: the title, the people, the place, the
// notes and the calendar it is in are never read from the calendar, so there is nothing of them to
// keep or leak.
/// When an event on the person's calendar takes place, and nothing else about it.
public struct CalendarEvent: Hashable, Sendable {
    /// When it starts.
    public let start: Date
    /// When it ends; an end before the start reads as the start.
    public let end: Date
    /// Whether it fills whole days rather than a span of hours, as a birthday or a holiday does.
    public let isAllDay: Bool

    /// An event from `start` to `end`.
    ///
    /// - Parameters:
    ///   - start: When it starts.
    ///   - end: When it ends; an end before the start reads as the start.
    ///   - isAllDay: Whether it fills whole days.
    public init(start: Date, end: Date, isAllDay: Bool) {
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
    }
}
