import Foundation
import HealthTimelineModule

/// One band of the person's Health data under the weather's on the chart of all the weather: a bar a
/// night or a level a day, or a week's mean of either.
struct HealthBand {
    /// What the band draws.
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

    /// The values the vertical axis spans: a night's hours from zero, as a bar's height is read from its
    /// foot, and the heart rate variability's own range with room either side, as the weather's lines have.
    var values: ClosedRange<Double> {
        switch quantity {
        case .sleep: 0 ... (marks.map(\.value).max() ?? 1) * 1.1
        case .heartRateVariability: points.paddedRange
        }
    }

    // A whole hour under the longest night rather than its own length: "7 h" is read at a glance, and
    // the label says a night to the minute.
    /// The values the vertical axis writes: zero and the last whole hour the longest night reached, or its
    /// tenths under an hour; the lowest and the highest heart rate variability.
    func axisValues(locale: Locale) -> [Double] {
        guard let low = marks.map(\.value).min(), let high = marks.map(\.value).max() else { return [] }
        switch quantity {
        case .sleep: return [0, high >= 1 ? high.rounded(.down) : high]
        case .heartRateVariability: return quantity.axisLabel(low, locale: locale) == quantity.axisLabel(high, locale: locale) ? [low] : [low, high]
        }
    }

    /// The marks as points at the start of the day or week each stands for, for the Audio Graph.
    var points: [TimelineChart.Point] {
        marks.map { TimelineChart.Point(time: $0.days.start, value: $0.value) }
    }
}

extension HealthBand {
    /// What a band draws, in the order the bands stand under the weather's.
    enum Quantity: CaseIterable, Hashable {
        /// Hours asleep.
        case sleep
        /// Heart rate variability.
        case heartRateVariability

        /// The band's name, as its label writes it and VoiceOver says it.
        var title: String {
            switch self {
            case .sleep: "Sleep"
            case .heartRateVariability: "Heart rate variability"
            }
        }

        /// The accessibility identifier tests find the band by.
        var identifier: String {
            switch self {
            case .sleep: "sleepBand"
            case .heartRateVariability: "heartRateVariabilityBand"
            }
        }
    }
}

extension HistoryHealth {
    /// The bands of the kinds that have something to draw, top to bottom, while the charts show
    /// `period`; none for another period's.
    func bands(over period: HistoryPeriod) -> [HealthBand] {
        guard period == self.period else { return [] }
        return HealthBand.Quantity.allCases.map { HealthBand(quantity: $0, timeline: timeline) }.filter { !$0.marks.isEmpty }
    }
}

extension HealthBand.Quantity {
    /// How the vertical axis writes `value`: "7 h", "0.5 h", or "48".
    func axisLabel(_ value: Double, locale: Locale) -> String {
        switch self {
        case .sleep: "\(value.formatted(.number.precision(.fractionLength(0 ... 1)).locale(locale)))\u{00A0}h"
        case .heartRateVariability: value.digits(locale)
        }
    }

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
