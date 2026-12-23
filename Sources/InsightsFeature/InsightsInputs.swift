import CalendarService
import Foundation
import HealthService
import MigraineLog

// The stores' revisions rather than what they hold: reading them to compare is what the screen
// avoids. The access and the app's own switches rather than the calendar's and Health's data, which
// change on their own and are read again when the hour moves; a change of what the person shares,
// or lets the app use, is one they expect to see at once. The whole hour, as the analysis counts in whole hours.
// The time zone and the region as plain values beside the units: the insights' calendar is the
// autoupdating one, which compares equal to itself whatever zone or region it stands for, so a move
// would keep insights whose days and holidays were counted before it. The same reading as the risk
// service's RiskInputs, duplicated rather than shared, as neither module imports the other.
// Rejected: comparing the Calendar alone (equal across a move, as above).
/// What the insights shown were worked out from, as far as the screen can tell without reading it:
/// the log's, the history's and the hunches' revisions, the whole hour of now, the units, the time zone and region
/// the days and holidays are counted in, the main kind of pain, and what the person lets the app read
/// and use.
struct InsightsInputs: Hashable, Sendable {
    /// The migraine log's revision.
    let logRevision: Int
    /// The pressure history's revision.
    let historyRevision: Int
    /// The hunches' revision.
    let hunchRevision: Int
    /// The whole UTC hour now falls in.
    let hour: Date
    /// The units, language and calendar the insights are written in.
    let units: InsightUnits
    /// The identifier of the time zone the person's days are counted in, as it stands now.
    let timeZone: String
    /// The region whose public holidays count, as it stands now, or `nil` when the locale has none.
    let region: Locale.Region?
    /// The kind the one-tap button logs, which an empty log's insights name.
    let mainKind: PainKind
    /// Whether the person lets the app read their calendar.
    let calendarAccess: CalendarAccess
    /// Whether the person was asked for their Health data, or `nil` when that can't be told.
    let healthAccess: HealthFeatureAccess?
    /// How many medications the person shares, or `nil` when that can't be told.
    let medicationAccess: MedicationAccess?
    /// Whether the person lets the app use their calendar (``/CalendarService/CalendarUsePreference``).
    let usesCalendar: Bool
    /// Whether the person lets the app use their Health data (``/HealthService/HealthUsePreference``).
    let usesHealth: Bool
    /// Whether the person lets the app use their medications (``/HealthService/MedicationUsePreference``).
    let usesMedications: Bool

    /// The inputs of insights written in `units` from the other values given, the time zone of
    /// `units`' calendar and its locale's region (the device's when it has no locale) read as they
    /// stand now.
    init(
        logRevision: Int,
        historyRevision: Int,
        hunchRevision: Int,
        hour: Date,
        units: InsightUnits,
        mainKind: PainKind,
        calendarAccess: CalendarAccess,
        healthAccess: HealthFeatureAccess?,
        medicationAccess: MedicationAccess?,
        usesCalendar: Bool,
        usesHealth: Bool,
        usesMedications: Bool
    ) {
        self.logRevision = logRevision
        self.historyRevision = historyRevision
        self.hunchRevision = hunchRevision
        self.hour = hour
        self.units = units
        timeZone = units.calendar.timeZone.identifier
        region = (units.calendar.locale ?? .autoupdatingCurrent).region
        self.mainKind = mainKind
        self.calendarAccess = calendarAccess
        self.healthAccess = healthAccess
        self.medicationAccess = medicationAccess
        self.usesCalendar = usesCalendar
        self.usesHealth = usesHealth
        self.usesMedications = usesMedications
    }
}
