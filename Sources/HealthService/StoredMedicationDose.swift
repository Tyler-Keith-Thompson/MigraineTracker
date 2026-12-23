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

    /// HealthKit's identifier of the sample that records the event, its `uuid`: opaque, and the
    /// same on every read of that sample.
    package let sampleIdentifier: UUID
    /// The medication the dose was logged for.
    package let medication: MedicationConceptIdentifier
    /// When the dose was logged as taken, or the start of the time its log covers: HealthKit's
    /// `startDate`.
    package let date: Date
    /// The end of the time its log covers: HealthKit's `endDate`, which is `date` for a log of one
    /// moment.
    package let endDate: Date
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
    ///   - sampleIdentifier: HealthKit's identifier of the sample; a new one unless given.
    ///   - medication: The medication it was logged for.
    ///   - date: When it was logged as taken.
    ///   - endDate: The end of the time its log covers; `date` unless given.
    ///   - logStatus: What the person logged.
    ///   - scheduleType: Whether it was logged as needed or from a reminder.
    ///   - scheduledDate: When the reminder it answers was set for; `nil` unless given.
    package init(
        sampleIdentifier: UUID = UUID(),
        medication: MedicationConceptIdentifier,
        date: Date,
        endDate: Date? = nil,
        logStatus: LogStatus,
        scheduleType: MedicationDose.ScheduleType,
        scheduledDate: Date? = nil
    ) {
        self.sampleIdentifier = sampleIdentifier
        self.medication = medication
        self.date = date
        self.endDate = endDate ?? date
        self.logStatus = logStatus
        self.scheduleType = scheduleType
        self.scheduledDate = scheduledDate
    }
}
