import Foundation
import TrainingSetModule

extension _MigraineRiskService {
    /// The whole hour of UTC at or before `date`.
    static func wholeHour(before date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
    }

    /// The hours a model of the risks at `now` is fitted to: the ``trainingSpan`` before the last whole
    /// hour less a day, whose examples' labels are known.
    static func trainingHours(at now: Date) -> Range<Date> {
        let trainedThrough = wholeHour(before: now).addingTimeInterval(-TimeInterval(TrainingSet.defaultHorizonInHours) * 60 * 60)
        return trainedThrough.addingTimeInterval(-trainingSpan) ..< trainedThrough
    }
}
