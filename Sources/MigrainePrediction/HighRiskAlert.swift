import Foundation

// A rolling day rather than a calendar one: two alerts minutes apart across midnight would be two
// in a day by the person's reckoning, and a rolling day needs no time zone.
/// When the person is told the risk turned high (charter D5): when the risk is high and the last
/// risk worked out wasn't, and no alert went out in the 24 hours before.
///
/// A value: each risk worked out gives the next one with ``recording(_:at:sent:)``.
public struct HighRiskAlert: Hashable, Sendable, Codable {
    /// How long after an alert the next may go out: 24 hours.
    public static let minimumInterval: TimeInterval = 24 * 60 * 60

    /// The level of the last risk worked out, or `nil` before the first.
    public let lastLevel: RiskLevel?
    /// When the last alert went out, or `nil` before the first.
    public let lastSent: Date?

    /// A record of the last level worked out and when the last alert went out; none of either
    /// unless given.
    ///
    /// - Parameters:
    ///   - lastLevel: The level of the last risk worked out.
    ///   - lastSent: When the last alert went out.
    public init(lastLevel: RiskLevel? = nil, lastSent: Date? = nil) {
        self.lastLevel = lastLevel
        self.lastSent = lastSent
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
        HighRiskAlert(lastLevel: level, lastSent: sent ? now : lastSent)
    }
}
