import Foundation

// What an hour labelled without an attack is worth. Nobody logs "nothing happened", so most of these
// hours are only silence, and a stretch with no entry and no answer at all may be weeks the person
// didn't use the app. Two weeks of it is ordinary for someone with a few attacks a month; past that
// an hour counts less the further it is from anything the person did, and never under a quarter, as
// silence still mostly means no pain.
//
// A No says there was no pain of the kind when it was asked, not that none came in the day after. An
// hour's label is about the 24 hours after it, so a No at H bears on the hours before H, whose day
// ahead holds H, and on none from H on. The hour just before H had nearly its whole day still to
// come, so the No says little of it; the hour a day before H had all of it behind, with the person
// saying at its end that they had no pain. So the No adds the share of the day that had passed, up to
// a second whole hour's worth. It adds nothing to an hour an attack followed: the entry is what the
// person logged, and it stands. Rejected: a No as a label of its own, which would claim a day it
// doesn't speak for.
extension PainLog {
    /// How long after the nearest sign of use, or before it, an hour without an attack counts in full:
    /// 14 days.
    static let fullWeightSpan: TimeInterval = 14 * 24 * 60 * 60
    /// The least an hour without an attack counts, however far from any sign of use.
    static let leastWeight = 0.25

    /// How much the hour at `hour` counts in a fit, against 1 for an ordinary hour.
    ///
    /// An hour with an attack in the `horizonInHours` after it counts 1. Any other counts 1 within 14
    /// days of an entry of any kind or of an answer, and past that 14 over the days to the nearest,
    /// but at least a quarter; and up to 1 more when the person said, by the end of the hours after
    /// it, that they had no pain of the model's kind.
    ///
    /// - Parameters:
    ///   - hour: The hour.
    ///   - label: Whether an attack of the model's kind started in the hours after it.
    ///   - horizonInHours: How many hours after it the label looks at.
    /// - Returns: The weight, from 0.25 through 2.
    /// - Complexity: O(*n*) for *n* entries and answers.
    public func weight(at hour: Date, label: Bool, horizonInHours: Int = TrainingSet.defaultHorizonInHours) -> Double {
        guard !label else { return 1 }
        let horizon = TimeInterval(horizonInHours) * 60 * 60
        let denied = ownKindDenials.lazy
            .map { $0.timeIntervalSince(hour) }
            .filter { $0 > 0 && $0 <= horizon }
            .max() ?? 0
        return silenceWeight(at: hour) + denied / horizon
    }

    /// How much of an hour the silence around `hour` leaves: 1 near a sign of use, less far from one.
    private func silenceWeight(at hour: Date) -> Double {
        let nearestEntry = entries.lazy.map { abs($0.start.timeIntervalSince(hour)) }.min() ?? .infinity
        let nearestAnswer = (answers + ownKindDenials).lazy.map { abs($0.timeIntervalSince(hour)) }.min() ?? .infinity
        return max(Self.leastWeight, min(1, Self.fullWeightSpan / min(nearestEntry, nearestAnswer)))
    }
}
