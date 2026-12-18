import Foundation

// In the log rather than in the history screen: which entries are of one category is a fact about
// the log, and a pure one, so it is tested and mutated here rather than through the screen's views.
// An enum rather than an optional category, so "every kind" is a choice with a name of its own.
/// Which kinds of pain a screen shows of the log: every kind, or the entries of one category alone.
public enum PainKindFilter: Sendable, Hashable {
    /// Every kind.
    case all
    /// The entries of one category alone.
    case only(PainKind.Category)

    /// The choices a screen offers over a log holding `categories`: every kind, then each category in
    /// the order given; none while the log holds fewer than two, since there is nothing to pick
    /// between.
    ///
    /// - Parameter categories: The categories the log holds, each once, in the order to offer them.
    /// - Returns: ``all`` and one ``only(_:)`` for each category, or no choice at all.
    /// - Complexity: O(*n*), where *n* is the number of categories.
    public static func choices(among categories: [PainKind.Category]) -> [PainKindFilter] {
        guard categories.count > 1 else { return [] }
        return [.all] + categories.map(PainKindFilter.only)
    }

    /// Whether the filter shows `entry`: every entry for ``all``, those of its category for
    /// ``only(_:)``.
    public func includes(_ entry: MigraineEntry) -> Bool {
        switch self {
        case .all: true
        case .only(let category): entry.kind.category == category
        }
    }

    // A pick outlives the entries it was made over: deleting the last entry of the category picked
    // would otherwise leave a screen showing nothing, with no button left to undo the pick.
    /// The filter as it applies over a log holding `categories`: this one while it is one of the
    /// ``choices(among:)``, ``all`` otherwise.
    ///
    /// - Parameter categories: The categories the log holds.
    /// - Returns: This filter, or ``all`` when the log holds fewer than two categories or not the one
    ///   this filter picks.
    /// - Complexity: O(*n*), where *n* is the number of categories.
    public func resolved(among categories: [PainKind.Category]) -> PainKindFilter {
        Self.choices(among: categories).contains(self) ? self : .all
    }
}
