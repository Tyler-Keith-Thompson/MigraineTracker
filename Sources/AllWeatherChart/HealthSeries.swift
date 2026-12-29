import Foundation
import HealthTimelineModule

/// One kind of the person's Health data on the chart of all the weather: a bar a night or a level a day,
/// or a week's mean of either.
package struct HealthSeries {
    /// What the marks measure.
    let quantity: Quantity
    /// The nights and days it is drawn from.
    let timeline: HealthTimeline

    /// The marks with room on the chart, oldest first; one at least.
    var marks: [HealthTimeline.Mark] {
        let marks = switch quantity {
        case .sleep: timeline.nights
        case .heartRateVariability: timeline.heartRateVariability
        }
        return marks.filter { $0.drawn != nil }
    }

    /// The mark told at `date`: the night holding it or the last to end in the 24 hours before it, or
    /// the day holding it; by the week, the week holding it.
    func mark(at date: Date) -> HealthTimeline.Mark? {
        switch quantity {
        case .sleep: timeline.night(at: date)
        case .heartRateVariability: timeline.heartRateVariability(at: date)
        }
    }

    // A night from zero, as a bar's height is read from its foot; the heart rate variability, a level
    // with no foot, from its own lowest.
    /// The values the series spans on the plot: from zero to the longest night, or from the lowest heart
    /// rate variability to the highest; nil while there is no mark.
    var extremes: ClosedRange<Double>? {
        let values = marks.map(\.value)
        guard let low = values.min(), let high = values.max() else { return nil }
        return switch quantity {
        case .sleep: 0 ... max(high, 0)
        case .heartRateVariability: low ... high
        }
    }

    // Held to the plot's own times, as Swift Charts draws past them, and the marks can be a reading
    // older than the axis while the screen reads them again. A level stands in from its day's ends, and
    // a week's bar from its week's, or a run of them would read as one line or one shape.
    /// Each mark's part of a plot over `domain`, and its value.
    func bars(within domain: ClosedRange<Date>) -> [Bar] {
        marks.compactMap { mark in
            guard let drawn = mark.drawn?.intersection(with: DateInterval(start: domain.lowerBound, end: domain.upperBound)),
                  drawn.duration > 0
            else { return nil }
            let standsAlone = timeline.grain == .day && quantity == .sleep
            let inset = standsAlone ? 0 : drawn.duration / 10
            return Bar(
                start: drawn.start.addingTimeInterval(inset), end: drawn.end.addingTimeInterval(-inset),
                value: mark.value, isWellBelowUsual: mark.isWellBelowUsual
            )
        }
    }

    /// One night's or week's bar, or one day's or week's level.
    struct Bar: Equatable {
        let start: Date
        let end: Date
        let value: Double
        /// Whether the plot makes it stand out, as well below what is usual.
        var isWellBelowUsual = false
    }
}

extension HealthSeries {
    // No resting heart rate, though one well over its usual beside a low variability says more than either:
    // shown on the variability's level it would be a mark no entry of the key explains, and as a series a
    // seventh in a plot this low.
    /// What the marks measure, in the order the key names them after the weather's.
    package enum Quantity: CaseIterable, Hashable {
        /// Hours asleep.
        case sleep
        /// Heart rate variability.
        case heartRateVariability

        /// The series' name, as the key writes it and VoiceOver says it.
        var title: String {
            switch self {
            case .sleep: "Sleep"
            case .heartRateVariability: "Heart rate variability"
            }
        }
    }
}

extension HistoryHealth {
    /// The kinds that have something to draw, while the charts show `period`; none for another
    /// period's.
    func series(over period: HistoryPeriod) -> [HealthSeries] {
        guard period == self.period else { return [] }
        return HealthSeries.Quantity.allCases.map { HealthSeries(quantity: $0, timeline: timeline) }.filter { !$0.marks.isEmpty }
    }
}

extension HealthSeries.Quantity {
    /// `value` with its unit: "7 h 12 min", "48 ms".
    func written(_ value: Double, locale: Locale) -> String {
        switch self {
        case .sleep:
            let (hours, minutes) = value.hoursAndMinutes
            let parts = [
                hours > 0 ? "\(hours.digits(locale))\u{00A0}h" : nil,
                minutes > 0 || hours == 0 ? "\(minutes.digits(locale))\u{00A0}min" : nil
            ]
            return parts.compactMap(\.self).joined(separator: " ")
        case .heartRateVariability:
            return "\(value.digits(locale))\u{00A0}ms"
        }
    }

    /// `usual` as the key writes it under a value, whose unit it leaves to that: "7 h 30 min", "52".
    func writtenUsual(_ usual: Double, locale: Locale) -> String {
        switch self {
        case .sleep: written(usual, locale: locale)
        case .heartRateVariability: usual.digits(locale)
        }
    }

    /// `value` as short as a key of symbols writes it: "7h 12m", "48\u{00A0}ms".
    func compact(_ value: Double, locale: Locale) -> String {
        switch self {
        case .sleep:
            let (hours, minutes) = value.hoursAndMinutes
            return [
                hours > 0 ? "\(hours.digits(locale))h" : nil,
                minutes > 0 || hours == 0 ? "\(minutes.digits(locale))m" : nil
            ]
            .compactMap(\.self)
            .joined(separator: "\u{00A0}")
        case .heartRateVariability: return written(value, locale: locale)
        }
    }

    /// `value` as VoiceOver says it: "7 hours 12 minutes", "48 milliseconds".
    func spoken(_ value: Double, locale: Locale) -> String {
        switch self {
        case .sleep:
            let (hours, minutes) = value.hoursAndMinutes
            let parts = [
                hours > 0 ? "\(hours.digits(locale)) \(hours == 1 ? "hour" : "hours")" : nil,
                minutes > 0 || hours == 0 ? "\(minutes.digits(locale)) \(minutes == 1 ? "minute" : "minutes")" : nil
            ]
            return parts.compactMap(\.self).joined(separator: " ")
        case .heartRateVariability:
            let digits = value.digits(locale)
            return "\(digits) \(value.rounded() == 1 ? "millisecond" : "milliseconds")"
        }
    }
}

// The insights' episode cards write a sleep and a heart rate variability the same way (InsightUnits),
// again there rather than shared: a few lines, and neither screen's module knows the other's.
extension Double {
    /// This many hours as whole hours and the minutes left, to the nearest minute.
    fileprivate var hoursAndMinutes: (hours: Double, minutes: Double) {
        let minutes = (self * 60).rounded()
        return ((minutes / 60).rounded(.down), minutes.truncatingRemainder(dividingBy: 60))
    }

    /// This number rounded to a whole one, for `locale`: "48".
    fileprivate func digits(_ locale: Locale) -> String {
        rounded().formatted(.number.grouping(.never).precision(.fractionLength(0)).locale(locale))
    }
}
