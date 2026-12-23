import Foundation
import HealthService

/// One dose event as the Medication events entry shows it: what the Health store returned, its
/// medication named only by a letter.
struct MedicationEvent: Hashable {
    /// The first 8 hexadecimal characters of the HealthKit sample's identifier, which tell two
    /// events apart, or show that two reads returned the same sample, without saying anything about
    /// the dose.
    let sample: String
    /// The medication's stand-in name, "Medication A" for the first one to appear, never the
    /// medication's own name or identifier.
    let medication: String
    /// What the person logged, as the store read it from HealthKit's log status.
    let logStatus: StoredMedicationDose.LogStatus
    /// HealthKit's `startDate`.
    let start: Date
    /// HealthKit's `endDate`.
    let end: Date
    /// HealthKit's `scheduledDate`, `nil` when it has none.
    let scheduled: Date?
    /// HealthKit's schedule type.
    let scheduleType: MedicationDose.ScheduleType
}

extension MedicationEvent {
    // Sorted so the list and its letters come out the same on every read, as HealthKit returns the
    // events in no set order; the index breaks a tie, since the standard library's sort isn't
    // stable.
    /// The events `doses` holds, earliest start first (then the earlier scheduled time, one with none
    /// first, then the earlier end), each medication lettered in the order it first appears there.
    ///
    /// - Parameter doses: The dose events the Health store returned.
    /// - Returns: One event a dose.
    /// - Complexity: O(*n* log *n*) for *n* doses.
    static func events(from doses: [StoredMedicationDose]) -> [MedicationEvent] {
        let sorted = doses.enumerated().sorted(by: precedes).map(\.element)
        var letters: [MedicationConceptIdentifier: String] = [:]
        return sorted.map { dose in
            let letter = letters[dose.medication] ?? letter(at: letters.count)
            letters[dose.medication] = letter
            return MedicationEvent(
                sample: String(dose.sampleIdentifier.uuidString.prefix(8)),
                medication: "Medication \(letter)",
                logStatus: dose.logStatus,
                start: dose.date,
                end: dose.endDate,
                scheduled: dose.scheduledDate,
                scheduleType: dose.scheduleType
            )
        }
    }

    /// The letters of the medication at `index` in order of appearance: A to Z, then AA, AB and so
    /// on, as a spreadsheet names its columns.
    ///
    /// - Parameter index: The medication's place, from 0.
    static func letter(at index: Int) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var remaining = index + 1
        var letters = ""
        while remaining > 0 {
            remaining -= 1
            letters.insert(alphabet[remaining % alphabet.count], at: letters.startIndex)
            remaining /= alphabet.count
        }
        return letters
    }

    /// Whether `lhs` comes before `rhs` in the list.
    private static func precedes(
        _ lhs: (offset: Int, element: StoredMedicationDose),
        _ rhs: (offset: Int, element: StoredMedicationDose)
    ) -> Bool {
        let left = lhs.element
        let right = rhs.element
        if left.date != right.date { return left.date < right.date }
        if left.scheduledDate != right.scheduledDate {
            return (left.scheduledDate ?? .distantPast) < (right.scheduledDate ?? .distantPast)
        }
        if left.endDate != right.endDate { return left.endDate < right.endDate }
        return lhs.offset < rhs.offset
    }
}
