import Foundation

// A rolling day rather than a calendar one: two alerts minutes apart across midnight would be two
// in a day by the person's reckoning, and a rolling day needs no time zone.
// The match's alert in the same record rather than one of its own: the service keeps, remembers and
// fails closed on one record a kind, and a second threaded beside it would need all three again.
// Its fields are optional, so a record kept before it reads with neither.
/// When the person is told the risk turned high (charter D5): when the risk is high and the last
/// risk worked out wasn't, and no alert went out in the 24 hours before. And, for a person who asked
/// for it, when they are told the weather looks like their episodes' days: when it matches and the
/// last risk worked out with the match alert on didn't, and no such alert went out in the 24 hours
/// before.
///
/// A value: each risk worked out gives the next one with ``recording(_:at:sent:)`` and, while the
/// person wants the match's alert, ``recordingMatch(_:at:sent:)``.
public struct HighRiskAlert: Hashable, Sendable, Codable {
    /// How long after an alert the next may go out: 24 hours.
    public static let minimumInterval: TimeInterval = 24 * 60 * 60

    /// The level of the last risk worked out, or `nil` before the first.
    public let lastLevel: RiskLevel?
    /// When the last alert went out, or `nil` before the first.
    public let lastSent: Date?
    /// Whether the last risk worked out while the person wanted the match's alert matched, or `nil`
    /// before the first.
    public let lastMatched: Bool?
    /// When the last alert of a match went out, or `nil` before the first.
    public let lastMatchSent: Date?

    /// A record of the last level worked out and when the last alert went out, and of the last match
    /// and when its last alert went out; none of any unless given.
    ///
    /// - Parameters:
    ///   - lastLevel: The level of the last risk worked out.
    ///   - lastSent: When the last alert went out.
    ///   - lastMatched: Whether the last risk worked out with the match's alert on matched.
    ///   - lastMatchSent: When the last alert of a match went out.
    public init(lastLevel: RiskLevel? = nil, lastSent: Date? = nil, lastMatched: Bool? = nil, lastMatchSent: Date? = nil) {
        self.lastLevel = lastLevel
        self.lastSent = lastSent
        self.lastMatched = lastMatched
        self.lastMatchSent = lastMatchSent
    }

    /// Whether an alert is due now that the risk is `level` at `now`.
    ///
    /// - Parameters:
    ///   - level: The risk just worked out.
    ///   - now: When it was worked out.
    /// - Returns: `true` when `level` is high, the last level wasn't, and no alert went out in the
    ///   ``minimumInterval`` before `now`; one sent after `now`, as when the clock was set back,
    ///   counts as within it.
    public func isDue(for level: RiskLevel, at now: Date) -> Bool {
        guard level == .high, lastLevel != .high else { return false }
        guard let lastSent else { return true }
        return now.timeIntervalSince(lastSent) >= Self.minimumInterval
    }

    /// The record after a risk of `level` was worked out at `now`, and an alert was sent then or not.
    ///
    /// - Parameters:
    ///   - level: The risk just worked out.
    ///   - now: When it was worked out.
    ///   - sent: Whether an alert went out for it.
    public func recording(_ level: RiskLevel, at now: Date, sent: Bool) -> HighRiskAlert {
        HighRiskAlert(lastLevel: level, lastSent: sent ? now : lastSent, lastMatched: lastMatched, lastMatchSent: lastMatchSent)
    }

    /// Whether an alert of a match is due now that the weather `matched` at `now`.
    ///
    /// - Parameters:
    ///   - matched: Whether the weather around now matched an episode's.
    ///   - now: When it was worked out.
    /// - Returns: `true` when it matched, the last risk worked out with the match's alert on didn't
    ///   (or there was none), and no alert of a match went out in the ``minimumInterval`` before
    ///   `now`; one sent after `now` counts as within it.
    public func isMatchDue(_ matched: Bool, at now: Date) -> Bool {
        guard matched, lastMatched != true else { return false }
        return lastMatchSent.map { now.timeIntervalSince($0) >= Self.minimumInterval } ?? true
    }

    /// The record after the weather `matched` or not at `now`, and an alert of it was sent then or
    /// not.
    ///
    /// - Parameters:
    ///   - matched: Whether the weather around now matched an episode's.
    ///   - now: When it was worked out.
    ///   - sent: Whether an alert went out for it.
    public func recordingMatch(_ matched: Bool, at now: Date, sent: Bool) -> HighRiskAlert {
        HighRiskAlert(lastLevel: lastLevel, lastSent: lastSent, lastMatched: matched, lastMatchSent: sent ? now : lastMatchSent)
    }
}
