import Foundation
import HealthTimelineModule
import PressureTimelineModule

// The words of the Health bands under the weather's: a night, a day or a week's mean, written on the
// band's label and said by every band's VoiceOver value.
extension MomentFormatter {
    /// What the band's label shows: the value at the moment selected, or its newest while none is, or
    /// "No reading".
    func value(of band: HealthBand, at moment: PressureMoment?) -> String {
        mark(of: band, at: moment).map { band.quantity.written($0.value, locale: locale) } ?? "No reading"
    }

    /// When the value on the band's label is from: "night to Dec 19", "Dec 19", "average a night, Dec
    /// 13 – 19, 2026"; `nil` with no value.
    func time(of band: HealthBand, at moment: PressureMoment?) -> String? {
        mark(of: band, at: moment).map { days(of: $0, in: band, spoken: false) }
    }

    /// The moment as VoiceOver says it on a Health band: when it was, the band's own value, the
    /// weather's, the other Health band's, and what started in it.
    func spoken(_ moment: PressureMoment, startingWith band: HealthBand, health: [HealthBand]) -> String {
        let others = health.filter { $0.quantity != band.quantity }
        let sentences = [spoken(band, at: moment)]
            + WeatherBand.Quantity.allCases.map { spoken($0, at: moment) }
            + others.map { spoken($0, at: moment) }
        return spoken(moment, saying: sentences)
    }

    /// The band's value at the moment in a sentence: "Sleep 7 hours 12 minutes, night to December 19.",
    /// "Heart rate variability, no reading."
    func spoken(_ band: HealthBand, at moment: PressureMoment) -> String {
        guard let mark = band.mark(at: moment.interval.start) else { return "\(band.quantity.title), no reading." }
        return "\(band.quantity.title) \(spoken(mark, in: band))."
    }

    /// What VoiceOver says the band holds while no moment is selected: "Latest 7 hours 12 minutes, night
    /// to December 19. From 5 hours to 8 hours 10 minutes."
    func summary(of band: HealthBand) -> String {
        guard let latest = band.marks.last, let low = band.marks.map(\.value).min(), let high = band.marks.map(\.value).max() else { return "" }
        let (lowest, highest) = (band.quantity.spoken(low, locale: locale), band.quantity.spoken(high, locale: locale))
        let range = lowest == highest ? "At \(lowest)." : "From \(lowest) to \(highest)."
        return "Latest \(spoken(latest, in: band)). \(range)"
    }

    /// The mark the label shows: the one at `moment`'s start, where its line stands, or the newest.
    private func mark(of band: HealthBand, at moment: PressureMoment?) -> HealthTimeline.Mark? {
        if let moment { band.mark(at: moment.interval.start) } else { band.marks.last }
    }

    private func spoken(_ mark: HealthTimeline.Mark, in band: HealthBand) -> String {
        "\(band.quantity.spoken(mark.value, locale: locale)), \(days(of: mark, in: band, spoken: true))"
    }

    /// The day or week `mark` stands for, a night's by the day it ended in.
    private func days(of mark: HealthTimeline.Mark, in band: HealthBand, spoken: Bool) -> String {
        switch (band.timeline.grain, band.quantity) {
        case (.day, .sleep): "night to \(day(of: mark, spoken: spoken))"
        case (.day, .heartRateVariability): day(of: mark, spoken: spoken)
        // The week up to today rather than to its end, as no night still to come is in its mean.
        case (.week, .sleep): "average a night, \(week(of: mark, spoken: spoken))"
        case (.week, .heartRateVariability): "average a day, \(week(of: mark, spoken: spoken))"
        }
    }

    private func day(of mark: HealthTimeline.Mark, spoken: Bool) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
        return mark.days.start.formatted(style.month(spoken ? .wide : .abbreviated).day())
    }

    private func week(of mark: HealthTimeline.Mark, spoken: Bool) -> String {
        // By its days even when only the first of them has begun.
        time(of: DateInterval(start: mark.days.start, end: max(mark.interval.end, mark.days.start.addingTimeInterval(86_400))), spoken: spoken)
    }
}
