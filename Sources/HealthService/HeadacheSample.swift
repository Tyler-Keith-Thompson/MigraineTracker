import Foundation

/// A headache as the app saves it to Health.
package struct HeadacheSample: Sendable, Hashable {
    /// When the headache started.
    package let start: Date
    /// When it ended; never before `start`.
    package let end: Date
    /// How bad it was.
    package let severity: HeadacheSeverity
    /// What ties the sample to the migraine it records, so a later save of the same migraine
    /// replaces it rather than adding a second.
    package let syncIdentifier: String
    /// Which save of the migraine this is: a save replaces an earlier one only with a higher
    /// version.
    package let syncVersion: Int

    /// A headache with every field given.
    package init(start: Date, end: Date, severity: HeadacheSeverity, syncIdentifier: String, syncVersion: Int) {
        self.start = start
        self.end = end
        self.severity = severity
        self.syncIdentifier = syncIdentifier
        self.syncVersion = syncVersion
    }
}
