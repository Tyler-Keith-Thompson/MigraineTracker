import CalendarService
import Foundation
import HealthService

// The stores' revisions rather than what they hold: reading the history to compare it would cost
// what working the risk out costs. The access and the switch rather than the data they let in: the
// calendar's and Health's data change on their own, and are read again when the hour moves; a
// change of what the person shares is one they expect to see at once.
// The hour rather than the minute: the risk reads how lately each kind was logged at the very time it
// is worked out (Features.reading(_:now:)), so one given again later in the hour is up to an hour
// behind on that. Accepted: a new entry changes the log's revision and counts at once, the number
// halves only every 6 hours, and keying on the minute would work the risk out again at nearly every
// look, which is what this saves.
// The time zone and the region as plain values rather than the calendar: the service's calendar is
// the autoupdating one, which compares equal to itself whatever zone or region it stands for, so a
// move would give the risk of the days as they were counted before it. Rejected: keeping the
// Calendar (equal across a move, as above), and its whole locale (a change of language alone
// changes no day and no holiday).
/// What the risks of now are worked out from, as far as the service can tell without reading it:
/// the log's and the history's revisions, the whole hour of now, the time zone and region the days
/// and holidays are counted in, what the person lets the app read and use, whether they asked to be
/// told of a forecast match, while they asked to be told when a hunch holds, the hunches' revision,
/// the revision of the watch's hours of movement, and whether the person's quiet hours hold now.
struct RiskInputs: Hashable, Sendable {
    /// The migraine log's revision.
    let logRevision: Int
    /// The pressure history's revision.
    let historyRevision: Int
    /// The whole UTC hour now falls in, which the fit and the recent example are counted from.
    let hour: Date
    /// The identifier of the time zone the person's days are counted in, as it stands now.
    let timeZone: String
    /// The region whose public holidays count, as it stands now, or `nil` when the locale has none.
    let region: Locale.Region?
    /// Whether the person lets the app read their calendar.
    let calendarAccess: CalendarAccess
    /// Whether the person was asked for their Health data, or `nil` when that can't be told.
    let healthAccess: HealthFeatureAccess?
    /// How many medications the person shares, or `nil` when that can't be told.
    let medicationAccess: MedicationAccess?
    /// Which of their data the person lets the app use: its own switches, beside the access.
    let dataUse: DataUse
    /// Whether the person asked to be told when the forecast matches their episodes.
    let tellsOfMatches: Bool
    /// The hunches' revision while the person asked to be told when one holds, `nil` while they
    /// didn't: a hunch written or removed then changes what is told of.
    let hunchRevision: Int?
    /// The revision of the watch's hours of movement.
    let movementRevision: Int
    // The quiet hours' edge rather than their minutes: a risk worked out inside them sends nothing,
    // so the first one after them, even within the same hour, is worked out again to ask about the
    // night and tell what was held back.
    /// Whether the person's quiet hours hold now.
    let isQuiet: Bool

    /// The inputs of the risks worked out in `calendar` from the other values given (no hunches told
    /// of unless `hunchRevision` is given, no hours of movement unless `movementRevision` is, outside the quiet
    /// hours unless `isQuiet`), its time zone and its locale's region (the device's when it has no locale) read as they stand now.
    init(
        logRevision: Int,
        historyRevision: Int,
        hour: Date,
        calendar: Calendar,
        calendarAccess: CalendarAccess,
        healthAccess: HealthFeatureAccess?,
        medicationAccess: MedicationAccess?,
        dataUse: DataUse,
        tellsOfMatches: Bool,
        hunchRevision: Int? = nil,
        movementRevision: Int = 0,
        isQuiet: Bool = false
    ) {
        self.logRevision = logRevision
        self.historyRevision = historyRevision
        self.hour = hour
        timeZone = calendar.timeZone.identifier
        region = (calendar.locale ?? .autoupdatingCurrent).region
        self.calendarAccess = calendarAccess
        self.healthAccess = healthAccess
        self.medicationAccess = medicationAccess
        self.dataUse = dataUse
        self.tellsOfMatches = tellsOfMatches
        self.hunchRevision = hunchRevision
        self.movementRevision = movementRevision
        self.isQuiet = isQuiet
    }
}
