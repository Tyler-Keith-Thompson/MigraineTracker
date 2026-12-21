import Foundation

/// One dose of a medication that the person logged as taken in the Health app's medications.
///
/// Only a dose logged as taken is one: a skipped dose, a reminder left unanswered or snoozed, and a
/// log the person undid are not.
public struct MedicationDose: Hashable, Sendable {
    /// How the person came to log a dose, as HealthKit records it.
    public enum ScheduleType: Hashable, Sendable, CaseIterable {
        /// Logged on its own, outside any reminder: a dose taken as needed.
        case asNeeded
        /// Logged from a reminder of the medication's schedule.
        case schedule
    }

    /// When the person took it.
    public let date: Date
    /// Whether they logged it as needed or from a reminder.
    public let scheduleType: ScheduleType

    /// A dose with every field given.
    ///
    /// - Parameters:
    ///   - date: When the person took it.
    ///   - scheduleType: Whether they logged it as needed or from a reminder.
    public init(date: Date, scheduleType: ScheduleType) {
        self.date = date
        self.scheduleType = scheduleType
    }
}
