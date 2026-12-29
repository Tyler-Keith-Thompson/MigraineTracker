import Foundation
import HealthTimelineModule

// What is usual for the person, as the chart of all the weather draws it.
extension HealthSeries {
    /// Whether any mark has a usual value, so the key keeps a line for it.
    var holdsUsual: Bool {
        marks.contains { $0.usual != nil }
    }

    // A fifth of the usual either side of it, whatever the values: fitted to the values alone, a week of
    // 50 to 52 ms would draw its 50 as far under the line as another week's 30.
    /// The values at the ends of the series' part of the plot: its ``extremes``, opened to hold what is
    /// usual, and for the heart rate variability from well below it to as far above; nil while there is no
    /// mark.
    var scale: ClosedRange<Double>? {
        extremes.map { extremes in
            let usual = marks.compactMap(\.usual)
            guard let low = usual.min(), let high = usual.max() else { return extremes }
            let share = HealthTimeline.wellBelowUsualShare
            return switch quantity {
            case .sleep: 0 ... max(extremes.upperBound, high)
            case .heartRateVariability: min(extremes.lowerBound, low * share) ... max(extremes.upperBound, high * (2 - share))
            }
        }
    }

    // Through the middle of each day rather than in steps, which would read as levels of their own. Whole
    // days for the sleep too, so the line runs on between the bars.
    /// The line of what is usual on a plot over `domain`: from the start of the first day or week with a
    /// usual value to the end of the last, broken at a mark without one; none with too few days for any.
    func usualLine(within domain: ClosedRange<Date>) -> [[TimelineChart.Point]] {
        let plot = DateInterval(start: domain.lowerBound, end: domain.upperBound)
        guard let shown = plot.intersection(with: timeline.span) else { return [] }
        return marks.split { $0.usual == nil }.compactMap { run in
            let days = run.compactMap { mark -> (days: DateInterval, usual: Double)? in
                guard let usual = mark.usual, let days = mark.days.intersection(with: shown), days.duration > 0 else { return nil }
                return (days, usual)
            }
            guard let first = days.first, let last = days.last else { return nil }
            let middles = days.map { TimelineChart.Point(time: $0.days.start.addingTimeInterval($0.days.duration / 2), value: $0.usual) }
            return [TimelineChart.Point(time: first.days.start, value: first.usual)] + middles
                + [TimelineChart.Point(time: last.days.end, value: last.usual)]
        }
    }
}
