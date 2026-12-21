import Foundation

/// A dose event the Health store holds: a dose of a medication the person logged in any way, taken
/// or not, as HealthKit's `HKMedicationDoseEvent` records it.
package struct StoredMedicationDose: Hashable, Sendable {
    /// What the person logged about a dose, as HealthKit's `HKMedicationDoseEvent.LogStatus` says.
    package enum LogStatus: Hashable, Sendable, CaseIterable {
        /// A reminder the person didn't answer.
        case notInteracted
        /// A reminder the system couldn't deliver.
        case notificationNotSent
        /// A reminder the person snoozed.
        case snoozed
        /// The person took the dose.
        case taken
        /// The person skipped the dose.
        case skipped
        /// The person undid what they had logged, or a status a later SDK adds.
        case notLogged
    }

    /// The medication the dose was logged for.
    package let medication: MedicationConceptIdentifier
    /// When the dose was logged as taken, or the time its log covers.
    package let date: Date
    /// What the person logged.
    package let logStatus: LogStatus
    /// Whether it was logged as needed or from a reminder.
    package let scheduleType: MedicationDose.ScheduleType
    /// When the reminder it answers was set for: always given for a dose logged from a reminder, and
    /// `nil` for one logged as needed, as HealthKit's `scheduledDate` is.
    package let scheduledDate: Date?

    /// A dose event with the fields given.
    ///
    /// - Parameters:
    ///   - medication: The medication it was logged for.
    ///   - date: When it was logged as taken.
    ///   - logStatus: What the person logged.
    ///   - scheduleType: Whether it was logged as needed or from a reminder.
    ///   - scheduledDate: When the reminder it answers was set for; `nil` unless given.
    package init(
        medication: MedicationConceptIdentifier,
        date: Date,
        logStatus: LogStatus,
        scheduleType: MedicationDose.ScheduleType,
        scheduledDate: Date? = nil
    ) {
        self.medication = medication
        self.date = date
        self.logStatus = logStatus
        self.scheduleType = scheduleType
        self.scheduledDate = scheduledDate
    }
}
