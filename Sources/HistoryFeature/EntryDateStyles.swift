import Foundation

// Apart from the screen, whose file would otherwise run past its length. The screen makes it from
// its environment and hands it to the panel for adding a migraine, which reads none of its own.
/// How the history screen writes when an entry started, in the screen's locale, calendar and time
/// zone.
struct EntryDateStyles {
    let locale: Locale
    let calendar: Calendar
    let timeZone: TimeZone

    /// The day an entry started on: "Tuesday, December 15, 2026".
    var day: Date.FormatStyle {
        Date.FormatStyle(date: .complete, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
    }

    // At the accessibility sizes the day's full name and month's run past the width of the row and
    // break inside a word; abbreviated, they wrap between words. VoiceOver reads the full ones.
    /// The day an entry started on, abbreviated: "Tue, Dec 15, 2026".
    var shortDay: Date.FormatStyle {
        Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
            .weekday(.abbreviated)
    }

    /// The time of day an entry started at: "3:42 PM".
    var timeOfDay: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
    }

    /// The day and time a migraine added started at: "Dec 15, 2026, 3:42 PM".
    var dayAndTime: Date.FormatStyle {
        Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
    }
}
