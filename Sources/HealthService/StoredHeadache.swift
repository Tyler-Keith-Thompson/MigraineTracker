import Foundation

/// A headache as Health gives it back.
package struct StoredHeadache: Sendable, Hashable {
    /// When the headache started.
    package let start: Date
    /// When it ended.
    package let end: Date
    /// How bad it was.
    package let severity: HeadacheSeverity
    /// Whether this app saved it, on this device or another.
    package let isFromThisApp: Bool

    /// A headache with every field given.
    package init(start: Date, end: Date, severity: HeadacheSeverity, isFromThisApp: Bool) {
        self.start = start
        self.end = end
        self.severity = severity
        self.isFromThisApp = isFromThisApp
    }
}
