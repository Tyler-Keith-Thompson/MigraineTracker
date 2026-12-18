import Foundation

/// One pain the person logged, a migraine unless they said another kind: when it started, and, once
/// they say, when it ended and how bad it was.
///
/// Two entries are equal when every field is, their identifiers included; two migraines logged at
/// the same moment are two entries.
public struct MigraineEntry: Sendable, Hashable, Identifiable {
    /// How bad a migraine was, in the three steps HealthKit records a headache's severity in.
    public enum Severity: Sendable, Hashable, CaseIterable {
        case mild
        case moderate
        case severe
    }

    /// What tells this entry from every other, the same for as long as it is kept.
    public let id: UUID
    /// When the migraine started.
    public let start: Date
    /// When the migraine ended, or nil while the person hasn't said.
    public let end: Date?
    /// How bad the migraine was, or nil while the person hasn't said.
    public let severity: Severity?
    /// What kind of pain it was.
    public let kind: PainKind

    /// Pain of `kind` that started at `start`, with no end or severity yet.
    ///
    /// - Parameters:
    ///   - id: What tells the entry from every other; a new one unless given.
    ///   - start: When the pain started.
    ///   - kind: What kind of pain it is; a migraine unless given.
    public init(id: UUID = UUID(), start: Date, kind: PainKind = .migraine) {
        self.init(id: id, start: start, end: nil, severity: nil, kind: kind)
    }

    // Package rather than public: an end and a severity are set by the screens that ask for them
    // (MT-21), whose API decides what an end before the start means; until then only the store,
    // reading back what it kept, and the tests make an entry with them.
    /// The entry with every field given.
    package init(id: UUID, start: Date, end: Date?, severity: Severity?, kind: PainKind = .migraine) {
        self.id = id
        self.start = start
        self.end = end
        self.severity = severity
        self.kind = kind
    }
}
