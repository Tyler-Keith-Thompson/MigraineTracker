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

    /// A series' value at the moment in a sentence: "Sleep 7 hours 12 minutes, night to December 19.",
    /// "Heart rate variability, no reading."
    func spoken(_ series: HealthSeries, at moment: PressureMoment) -> String {
        guard let mark = series.mark(at: moment.interval.start) else { return "\(series.quantity.title), no reading." }
        return "\(series.quantity.title) \(spoken(mark, in: series))."
    }

    /// What VoiceOver says the series holds while no moment is selected: "Latest 7 hours 12 minutes, night
    /// to December 19. From 5 hours to 8 hours 10 minutes."
    func summary(of series: HealthSeries) -> String {
        guard let latest = series.marks.last, let low = series.marks.map(\.value).min(), let high = series.marks.map(\.value).max() else { return "" }
        let (lowest, highest) = (series.quantity.spoken(low, locale: locale), series.quantity.spoken(high, locale: locale))
        let range = lowest == highest ? "At \(lowest)." : "From \(lowest) to \(highest)."
        return "Latest \(spoken(latest, in: series)). \(range)"
    }

    /// The mark the key shows: the one at `moment`'s start, where its line stands, or the newest.
    private func mark(of series: HealthSeries, at moment: PressureMoment?) -> HealthTimeline.Mark? {
        if let moment { series.mark(at: moment.interval.start) } else { series.marks.last }
    }

    private func spoken(_ mark: HealthTimeline.Mark, in series: HealthSeries) -> String {
        "\(series.quantity.spoken(mark.value, locale: locale)), \(days(of: mark, in: series))"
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
