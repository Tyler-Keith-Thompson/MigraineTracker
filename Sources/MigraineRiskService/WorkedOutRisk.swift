import Foundation
import MigrainePrediction

/// A risk the service worked out earlier, and when.
public struct WorkedOutRisk: Hashable, Sendable {
    /// The risk, for the 24 hours after ``workedOutAt``.
    public let risk: MigraineRisk
    /// When it was worked out.
    public let workedOutAt: Date

    /// The risk worked out at a time.
    ///
    /// - Parameters:
    ///   - risk: The risk.
    ///   - workedOutAt: When it was worked out.
    public init(risk: MigraineRisk, workedOutAt: Date) {
        self.risk = risk
        self.workedOutAt = workedOutAt
    }
}
