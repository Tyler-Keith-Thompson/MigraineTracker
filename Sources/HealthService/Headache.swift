import Foundation
import MigraineLog

/// A headache the person logged in Health through another app or the Health app itself.
public struct Headache: Sendable, Hashable {
    /// When the headache started.
    public let start: Date
    /// When it ended.
    public let end: Date
    /// How bad it was, or nil when it was logged without a severity.
    public let severity: MigraineEntry.Severity?

    /// A headache with every field given.
    public init(start: Date, end: Date, severity: MigraineEntry.Severity?) {
        self.start = start
        self.end = end
        self.severity = severity
    }
}

extension Headache {
    /// The headache `stored` records, or nil for a record that the person had none.
    init?(_ stored: StoredHeadache) {
        let severity: MigraineEntry.Severity?
        switch stored.severity {
        case .notPresent: return nil
        case .unspecified: severity = nil
        case .mild: severity = .mild
        case .moderate: severity = .moderate
        case .severe: severity = .severe
        }
        self.init(start: stored.start, end: stored.end, severity: severity)
    }
}
