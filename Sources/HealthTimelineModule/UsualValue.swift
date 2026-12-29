import Foundation

// The predictions' rule (TrainingSetModule's HealthBaselines: a median over 30 days before, from 7 with a
// value, never the time itself), written again rather than shared, as SleepSession is. It differs on
// purpose in what a day is: theirs are 24-hour spans back from the hour a prediction is made at, each with
// its latest heart rate variability, while these are the calendar days the chart draws, each with the
// mean its mark stands for, so the line is what is usual of the very marks beside it.
// HealthTimelineAgreementTests hold the two to one answer where a day has one sample.
extension HealthTimeline {
    /// How many calendar days before a mark's first one its usual value reads: 30.
    public static let usualDays = 30

    /// The fewest of those days with a value that give a usual one: 7.
    public static let fewestUsualDays = 7

    // For the heart rate variability, the insights' own limit (InsightsModule's Exposure, 20% under the
    // usual). Theirs for sleep is under 6 hours whoever sleeps them, which is every night of a person who
    // sleeps 5 and a half; a fifth under the usual is those same 6 hours for one who sleeps 7 and a half.
    /// The share of the usual value at or below which a mark is well below it: 0.8, a fifth under.
    public static let wellBelowUsualShare = 0.8
}

extension [HealthTimeline.Mark] {
    // A median, so one night of fever or one party doesn't move it.
    /// The median of these days' values over the ``HealthTimeline/usualDays`` days before `day`, which is
    /// itself left out, or `nil` for fewer than ``HealthTimeline/fewestUsualDays`` of them.
    ///
    /// - Parameters:
    ///   - day: The start of a day.
    ///   - calendar: The person's calendar, in their time zone.
    func usual(before day: Date, calendar: Calendar) -> Double? {
        let first = calendar.firstUsualDay(before: day)
        let values = filter { $0.days.start >= first && $0.days.start < day }.map(\.value).sorted()
        guard values.count >= HealthTimeline.fewestUsualDays else { return nil }
        let middle = values.count / 2
        return values.count.isMultiple(of: 2) ? (values[middle - 1] + values[middle]) / 2 : values[middle]
    }
}

extension Calendar {
    // The seconds stand in for a date beyond the calendar's range, which no sample's is.
    /// The start of the first of the ``HealthTimeline/usualDays`` days before `day`.
    func firstUsualDay(before day: Date) -> Date {
        startOfDay(for: date(byAdding: .day, value: -HealthTimeline.usualDays, to: day)
            ?? day.addingTimeInterval(-Double(HealthTimeline.usualDays) * 86_400))
    }
}
