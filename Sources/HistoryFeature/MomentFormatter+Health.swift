import Foundation
import HealthTimelineModule
import PressureTimelineModule

// The words of the Health data on the chart of all the weather: a night, a day or a week's mean, written
// in the key under the chart and said by the chart's VoiceOver value.
extension MomentFormatter {
    /// What the key shows of a series: the value at the moment selected, or its newest while none is, or
    /// "No reading".
    func value(of series: HealthSeries, at moment: PressureMoment?) -> String {
        mark(of: series, at: moment).map { series.quantity.written($0.value, locale: locale) } ?? "No reading"
    }

    /// When the value in the key is from, short enough for its column: "Dec 19", a night's by the day it
    /// ended in, or "average, Dec 13 – 19" for a week's mean; `nil` with no value.
    func time(of series: HealthSeries, at moment: PressureMoment?) -> String? {
        mark(of: series, at: moment).map { mark in
            switch series.timeline.grain {
            case .day: day(of: mark, spoken: false)
            case .week: "average, \(compactWeek(of: mark))"
            }
        }
    }

    /// What the key writes under the value in it: what was usual then, "usual 52", an empty line where
    /// another moment has one, or none in a series with too few days for any.
    func usual(of series: HealthSeries, at moment: PressureMoment?) -> SeriesKey.Usual {
        if let usual = mark(of: series, at: moment)?.usual {
            .value("usual \(series.quantity.writtenUsual(usual, locale: locale))")
        } else {
            series.holdsUsual ? .blank : .none
        }
    }

    /// A series' value at the moment in a sentence: "Sleep 7 hours 12 minutes, night to December 19, below
    /// your usual of 7 hours 30 minutes.", "Heart rate variability, no reading."
    func spoken(_ series: HealthSeries, at moment: PressureMoment) -> String {
        guard let mark = series.mark(at: moment.interval.start) else { return "\(series.quantity.title), no reading." }
        return "\(series.quantity.title) \(spoken(mark, in: series))."
    }

    /// What VoiceOver says the series holds while no moment is selected: "Latest 7 hours 12 minutes, night
    /// to December 19, below your usual of 7 hours 30 minutes. From 4 hours to 8 hours 10 minutes. 1 night well
    /// below your usual."
    func summary(of series: HealthSeries) -> String {
        let values = series.marks.map(\.value)
        guard let latest = series.marks.last, let least = values.min(), let most = values.max() else { return "" }
        let (lowest, highest) = (series.quantity.spoken(least, locale: locale), series.quantity.spoken(most, locale: locale))
        let range = lowest == highest ? "At \(lowest)." : "From \(lowest) to \(highest)."
        let low = series.marks.count(where: \.isWellBelowUsual)
        let stretch = switch (series.timeline.grain, series.quantity) {
        case (.day, .sleep): low == 1 ? "night" : "nights"
        case (.day, .heartRateVariability): low == 1 ? "day" : "days"
        case (.week, _): low == 1 ? "week" : "weeks"
        }
        let short = low == 0 ? nil : "\(low.formatted(.number.locale(locale))) \(stretch) well below your usual."
        return ["Latest \(spoken(latest, in: series)).", range, short].compactMap(\.self).joined(separator: " ")
    }

    /// The mark the key shows: the one at `moment`'s start, where its line stands, or the newest.
    private func mark(of series: HealthSeries, at moment: PressureMoment?) -> HealthTimeline.Mark? {
        if let moment { series.mark(at: moment.interval.start) } else { series.marks.last }
    }

    private func spoken(_ mark: HealthTimeline.Mark, in series: HealthSeries) -> String {
        ["\(series.quantity.spoken(mark.value, locale: locale))", days(of: mark, in: series), comparison(of: mark, in: series.quantity)]
            .compactMap(\.self).joined(separator: ", ")
    }

    // By the words rather than the values, so two said alike aren't told apart by a rounding.
    /// How `mark` compares with what was usual then: "well below your usual of 7 hours 30 minutes", "the
    /// same as your usual"; nil with no usual value.
    func comparison(of mark: HealthTimeline.Mark, in quantity: HealthSeries.Quantity) -> String? {
        mark.usual.map { usual in
            let spoken = quantity.spoken(usual, locale: locale)
            if spoken == quantity.spoken(mark.value, locale: locale) { return "the same as your usual" }
            return "\(mark.isWellBelowUsual ? "well below" : mark.value < usual ? "below" : "above") your usual of \(spoken)"
        }
    }

    /// The day or week `mark` stands for, as VoiceOver says it, a night's by the day it ended in.
    private func days(of mark: HealthTimeline.Mark, in series: HealthSeries) -> String {
        switch (series.timeline.grain, series.quantity) {
        case (.day, .sleep): "night to \(day(of: mark, spoken: true))"
        case (.day, .heartRateVariability): day(of: mark, spoken: true)
        // The week up to today rather than to its end, as no night still to come is in its mean.
        case (.week, .sleep): "average a night, \(week(of: mark))"
        case (.week, .heartRateVariability): "average a day, \(week(of: mark))"
        }
    }

    private func day(of mark: HealthTimeline.Mark, spoken: Bool) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
        return mark.days.start.formatted(style.month(spoken ? .wide : .abbreviated).day())
    }

    private func week(of mark: HealthTimeline.Mark) -> String {
        time(of: days(of: mark), spoken: true)
    }

    // Without the year, which the times under the plot say, as the key's columns are narrow.
    private func compactWeek(of mark: HealthTimeline.Mark) -> String {
        let days = days(of: mark)
        let lastDay = max(days.start, days.end.addingTimeInterval(-1))
        let style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).month(.abbreviated).day()
        return (days.start ..< lastDay).formatted(style)
    }

    /// The days of the week `mark` stands for up to its end, by its days even when only the first of them
    /// has begun.
    private func days(of mark: HealthTimeline.Mark) -> DateInterval {
        DateInterval(start: mark.days.start, end: max(mark.interval.end, mark.days.start.addingTimeInterval(86_400)))
    }
}
