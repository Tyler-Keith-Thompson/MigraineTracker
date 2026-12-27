import Foundation

/// One pain the person logged, a migraine unless they said another kind: when it started, and, once
/// they say, when it ended, how bad it was and what came before it.
///
/// Two entries are equal when every field the person gave is, their identifiers included, whenever
/// each was last changed; two migraines logged at the same moment are two entries.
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
    /// What the person said came before it; none until they say.
    public let triggers: Triggers
    // On the entry rather than from a second read of the log, which could see another version of it.
    // The log's own, as an entry not read back from it hasn't been kept.
    /// When the person last changed the entry, on whichever of their devices, as the log keeps it:
    /// when they logged it, if they haven't since. `nil` for an entry not read from the log, and for
    /// one kept before the log held that time.
    public let changedAt: Date?

    /// Pain of `kind` that started at `start`, with no end, severity or triggers yet.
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
    package init(
        id: UUID,
        start: Date,
        end: Date?,
        severity: Severity?,
        kind: PainKind = .migraine,
        triggers: Triggers = Triggers(),
        changedAt: Date? = nil
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.severity = severity
        self.kind = kind
        self.triggers = triggers
        self.changedAt = changedAt
    }

    // Without changedAt: the log keeps an entry as it was given and says when it did, so what it
    // reads back is the same entry.
    public static func == (first: MigraineEntry, second: MigraineEntry) -> Bool {
        first.id == second.id && first.start == second.start && first.end == second.end && first.severity == second.severity
            && first.kind == second.kind && first.triggers == second.triggers
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(start)
        hasher.combine(end)
        hasher.combine(severity)
        hasher.combine(kind)
        hasher.combine(triggers)
    }

    /// This entry with `triggers` in place of its own, and every other field as it is.
    ///
    /// - Parameter triggers: What came before it.
    /// - Returns: The same entry, its identifier included, with those triggers.
    public func replacingTriggers(with triggers: Triggers) -> MigraineEntry {
        MigraineEntry(id: id, start: start, end: end, severity: severity, kind: kind, triggers: triggers)
    }

    /// This entry with `start` in place of its own, and every other field as it is.
    ///
    /// - Parameter newStart: When the pain started.
    /// - Returns: The same entry, its identifier included, starting then.
    public func replacingStart(with newStart: Date) -> MigraineEntry {
        MigraineEntry(id: id, start: newStart, end: end, severity: severity, kind: kind, triggers: triggers)
    }

    /// This entry with `kind` in place of its own, and every other field as it is.
    ///
    /// - Parameter newKind: What kind of pain it was.
    /// - Returns: The same entry, its identifier included, of that kind.
    public func replacingKind(with newKind: PainKind) -> MigraineEntry {
        MigraineEntry(id: id, start: start, end: end, severity: severity, kind: newKind, triggers: triggers)
    }

    // The span RiskQuestionAnswer.duplicateWindow has, written again rather than depended on: that
    // module is built on this one.
    /// How far from this entry's start, either side, a tap for the same kind of pain is taken to
    /// repeat it: 2 hours.
    package static let repeatWindow: TimeInterval = 2 * 60 * 60

    // The kind in full rather than its category, as pain in the knees and pain in the hands are
    // two pains a person may well log one after the other.
    /// Whether a tap that logs `kind` at `now` probably repeats this entry, so a screen asks before it
    /// logs another: the same kind, a joint pain's place and another kind's name included, no more
    /// than 2 hours from this entry's start, either side.
    ///
    /// - Parameters:
    ///   - kind: The kind of pain the tap logs.
    ///   - now: When the person tapped.
    package func isProbablyRepeated(by kind: PainKind, at now: Date) -> Bool {
        kind == self.kind && abs(now.timeIntervalSince(start)) <= Self.repeatWindow
    }
}
