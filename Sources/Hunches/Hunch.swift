import Foundation
import MigraineLog

// Every condition must hold, never one of several: a rule of "or" is two hunches, each counted on its
// own, so the person reads which of them holds up. Rejected: "or" between conditions, which would
// count as held whenever the loosest part did and hide which part mattered (the owner's "29.6 at sea
// level or 24.6 from the phone" is two hunches).
// Kept in the store's module rather than in Insights, as MigraineEntry is kept in the log's: the
// store seals it, and Insights, which counts it against the history, already imports this module,
// where the store importing Insights would pull the training set and everything it reads into the
// sync.
/// A rule the person writes about what comes before their pain: one to three conditions on the
/// weather, the barometer or the air, which all hold at once, about one kind of pain or every kind.
///
/// Two hunches are equal when every field is, their identifiers included.
///
/// ```swift
/// let hunch = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
///     HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4),
///     HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11.1)
/// ])
/// ```
public struct Hunch: Sendable, Hashable, Identifiable {
    /// The most conditions a hunch holds: 3.
    public static let maximumConditionCount = 3

    /// What tells this hunch from every other, the same for as long as it is kept.
    public let id: UUID
    /// The kinds of pain it is about: every kind, or one category alone.
    public let kinds: PainKindFilter
    /// The conditions, all of which hold at an hour the hunch holds at, in the order the person
    /// wrote them.
    public let conditions: [HunchCondition]

    /// A hunch about `kinds` that holds at an hour where every one of `conditions` does.
    ///
    /// - Parameters:
    ///   - id: What tells it from every other; a new identifier unless given.
    ///   - kinds: The kinds of pain it is about; every kind unless given.
    ///   - conditions: Its conditions, 1 to ``maximumConditionCount``.
    /// - Throws: ``InvalidHunch/noConditions`` for none, or ``InvalidHunch/tooManyConditions`` for
    ///   more than ``maximumConditionCount``.
    public init(id: UUID = UUID(), kinds: PainKindFilter = .all, conditions: [HunchCondition]) throws(InvalidHunch) {
        guard !conditions.isEmpty else { throw .noConditions }
        guard conditions.count <= Self.maximumConditionCount else { throw .tooManyConditions }
        self.id = id
        self.kinds = kinds
        self.conditions = conditions
    }
}

/// Why conditions don't make a ``Hunch``.
public enum InvalidHunch: Error, Sendable, Hashable {
    /// There are none.
    case noConditions
    /// There are more than ``Hunch/maximumConditionCount``.
    case tooManyConditions
}
