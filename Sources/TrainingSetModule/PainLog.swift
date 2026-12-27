import Foundation

// The training set's own type rather than the pain log's entries: the two modules meet in the one
// that imports both, which says which entries are of the kind the model is for.
/// What the person logged, as a model of one kind of pain reads it: every entry of any kind, and what
/// they answered when asked whether they had that kind.
///
/// The entries give each hour its ``TrainingExample/LogFeatures``, and the entries and answers its
/// weight (``weight(at:label:horizonInHours:)``).
public struct PainLog: Hashable, Sendable {
    /// The kinds of pain told apart, each with a place of its own among the features.
    public enum Kind: Hashable, Sendable, CaseIterable {
        case migraine
        case headache
        /// Pain in any joint.
        case jointPain
        case backPain
        /// Every kind the person named.
        case other
    }

    /// What the person may note came before an entry.
    public enum Trigger: Hashable, Sendable, CaseIterable {
        case poorSleep
        case stress
        case alcohol
        case caffeine
        case skippedMeal
        case period
        case brightLight
        case strongSmell
        /// One the person named.
        case other
    }

    /// One entry of the log.
    public struct Entry: Hashable, Sendable {
        /// When the pain started.
        public let start: Date
        // When a change reached this device isn't kept with the entry, so one that synced hours after
        // it was made counts at hours when this device didn't hold it yet. Accepted: the person had
        // logged it by then, and a sync is most often a matter of minutes.
        /// When the entry was logged or last changed as it is now, on whichever of the person's devices
        /// that was, however much later it reached this one: it counts at no earlier hour.
        public let knownFrom: Date
        /// What kind of pain it was.
        public let kind: Kind
        /// Whether it is of the very kind the model is for.
        public let isOwnKind: Bool
        /// What the person noted came before it.
        public let triggers: Set<Trigger>

        /// An entry of the fields given.
        ///
        /// - Parameters:
        ///   - start: When the pain started.
        ///   - knownFrom: When the entry was logged or last changed, on whichever device, taken as
        ///     `start` when it is earlier; `start` unless given.
        ///   - kind: What kind of pain it was.
        ///   - isOwnKind: Whether it is of the very kind the model is for.
        ///   - triggers: What the person noted came before it; none unless given.
        public init(start: Date, knownFrom: Date? = nil, kind: Kind, isOwnKind: Bool, triggers: Set<Trigger> = []) {
            self.start = start
            self.knownFrom = max(start, knownFrom ?? start)
            self.kind = kind
            self.isOwnKind = isOwnKind
            self.triggers = triggers
        }
    }

    /// The entries, earliest start first.
    public let entries: [Entry]
    /// The kind the model is for. One the person named is ``Kind/other``, which its own entries leave
    /// to the other named kinds.
    public let ownKind: Kind
    /// When the person began logging: from then on, no entry says none was logged.
    public let loggingStart: Date
    /// When the person said they had no pain of the model's kind.
    public let ownKindDenials: [Date]
    /// When the person answered a question about any kind.
    public let answers: [Date]

    /// The log of `entries`, read by a model of `ownKind`.
    ///
    /// - Parameters:
    ///   - entries: The entries of every kind, in any order.
    ///   - ownKind: The kind the model is for.
    ///   - loggingStart: When the person began logging.
    ///   - ownKindDenials: When the person said they had no pain of the model's kind, in any order;
    ///     none unless given.
    ///   - answers: When the person answered a question about any kind, in any order; none unless
    ///     given.
    public init(entries: [Entry], ownKind: Kind, loggingStart: Date, ownKindDenials: [Date] = [], answers: [Date] = []) {
        self.entries = entries.filter { Sample.dates.contains($0.start.timeIntervalSince1970) }.sorted { $0.start < $1.start }
        self.ownKind = ownKind
        self.loggingStart = loggingStart
        self.ownKindDenials = ownKindDenials
        self.answers = answers
    }

    // Twenty-four hours: an untreated migraine lasts from 4 to 72, so a second entry within a day is
    // most often the same attack logged again, as it comes back or gets worse. Counted as two, it
    // would teach the model that a migraine follows a migraine. A day is also as far as a label looks
    // ahead, so no hour is labelled by two attacks. Counted from the attack's first entry, not its
    // last, so pain logged every day is an attack a day rather than one that never ends.
    /// How long after an attack's first entry another entry of its kind belongs to the same attack:
    /// 24 hours.
    public static let attackWindow: TimeInterval = 24 * 60 * 60

    /// When each attack among `starts` began: each start ``attackWindow`` or more after the one
    /// before it that began an attack.
    ///
    /// - Parameter starts: When each entry of one kind started, in any order.
    /// - Returns: The attacks' first starts, earliest first.
    /// - Complexity: O(*n* log *n*) for *n* starts.
    public static func attackStarts(of starts: some Sequence<Date>) -> [Date] {
        starts.sorted().reduce(into: []) { attacks, start in
            guard let latest = attacks.last, start.timeIntervalSince(latest) < attackWindow else {
                attacks.append(start)
                return
            }
        }
    }

    /// When each attack of the model's kind began, earliest first.
    public var ownAttackStarts: [Date] {
        Self.attackStarts(of: entries.filter(\.isOwnKind).map(\.start))
    }
}
