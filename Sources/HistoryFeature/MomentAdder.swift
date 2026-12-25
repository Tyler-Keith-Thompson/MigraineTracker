import Foundation
import PressureTimelineModule

// The start beside the add, so the button that adds can say it: a moment longer than an hour logs
// its middle (BackdatedStart), which the moment's own span, "7:00 – 9:00 PM", doesn't say. Rejected:
// logging a long moment's start instead, which over All, where a moment can be most of a day, is a
// worse guess at a time in it than its middle, and still a time the person wasn't shown.
/// Adding the person's main kind of pain at a moment selected on the history's charts in one tap:
/// the start a tap there logs, the words of the button that says it, and the add.
struct MomentAdder {
    /// When a migraine added at a moment starts.
    let start: (PressureMoment) -> Date
    /// Adds one at a moment.
    let add: (PressureMoment) -> Void
    /// How the words write the start.
    let dates: EntryDateStyles

    /// What the button that adds at `moment` says: "Add a migraine here" when it logs the moment's
    /// start, as the callout writes it, to the minute; else the start it logs, "Add a migraine at
    /// 8:00 PM", with its day when that isn't the moment's start's, "Add a migraine at 12:00 AM on
    /// Dec 16".
    func words(at moment: PressureMoment) -> String {
        let start = start(moment)
        guard !start.isInFirstMinute(of: moment.interval) else { return "Add a migraine here" }
        return "Add a migraine at \(dates.startWords(start, now: moment.interval.start))"
    }
}

extension Date {
    // Counted from the reference date, which starts a minute, as BackdatedStart rounds its start; every
    // time zone in use is a whole number of minutes from it, so the clock's minute is the same.
    /// Whether this date is in the minute `interval` starts in, the start the callout writes for it.
    fileprivate func isInFirstMinute(of interval: DateInterval) -> Bool {
        (timeIntervalSinceReferenceDate / 60).rounded(.down) == (interval.start.timeIntervalSinceReferenceDate / 60).rounded(.down)
    }
}
