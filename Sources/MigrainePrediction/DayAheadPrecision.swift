import Foundation

/// What a kind's notification does when its risk turns high: ask whether the pain is here, or, once
/// its day-ahead predictions have earned it, warn ahead.
public enum NotificationStage: String, Hashable, Sendable, CaseIterable {
    /// Ask "Are you having a migraine?": being told one is coming can bring it on.
    case asking
    /// Warn that the risk is high over the next day.
    case warning
}

// The newest predictions back to the first span holding both minimums, rather than a fixed count:
// predictions are hourly, so a day's high spell alone can make 20, and 20 from one or two days say
// little. Rolling, so precision that slips under 90% sends the kind back to asking at once.
// Counted in whole numbers (right × 10 ≥ predictions × 9), so exactly 90% earns it without a
// floating-point rounding deciding.
/// How right a kind's day-ahead predictions have been, and whether that earns warnings: its newest
/// scored predictions back to the first that make ``minimumPredictions`` on ``minimumDays`` different
/// days, at least 9 in 10 right (``requiredRight`` in ``requiredOutOf``).
public struct DayAheadPrecision: Hashable, Sendable {
    /// The fewest predictions that can earn warnings: 20.
    public static let minimumPredictions = 20
    /// The fewest different days they must fall on: 10.
    public static let minimumDays = 10
    /// How many must be right, of ``requiredOutOf``: 9.
    public static let requiredRight = 9
    /// Of how many: 10.
    public static let requiredOutOf = 10

    /// How many of the predictions counted were right.
    public let right: Int
    /// How many predictions were counted: the newest back to the first that meet both minimums, or
    /// every one scored while they don't.
    public let predictions: Int
    /// How many different days of the person's calendar those predictions fall on.
    public let days: Int

    /// The precision of `scores`, their days counted in `calendar`.
    ///
    /// - Parameters:
    ///   - scores: The kind's scored predictions, in any order.
    ///   - calendar: The calendar whose days the predictions are counted on.
    /// - Complexity: O(*n* log *n*) for *n* scores.
    public init(scores: [PredictionScore], calendar: Calendar) {
        var right = 0
        var counted = 0
        var days: Set<DateComponents> = []
        for score in scores.sorted(by: { $0.hour > $1.hour }) {
            right += score.isRight ? 1 : 0
            counted += 1
            days.insert(calendar.dateComponents([.era, .year, .month, .day], from: score.hour))
            if counted >= Self.minimumPredictions, days.count >= Self.minimumDays { break }
        }
        self.right = right
        predictions = counted
        self.days = days.count
    }

    /// Whether the predictions counted meet both minimums.
    public var isEnough: Bool {
        predictions >= Self.minimumPredictions && days >= Self.minimumDays
    }

    /// Whether the kind warns ahead: enough predictions, and at least 9 in 10 of them right.
    public var stage: NotificationStage {
        isEnough && right * Self.requiredOutOf >= predictions * Self.requiredRight ? .warning : .asking
    }
}
