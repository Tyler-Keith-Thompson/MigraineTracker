import DesignSystem
import PressureTimelineModule
import SwiftUI

/// Everything the history holds around each entry in one plot: the weather's sea-level pressure,
/// temperature and humidity and the US Air Quality Index as lines over each other, and, while the person
/// shares them in Health and the period holds some, their sleep and heart rate variability
/// (``OverlaidChart``).
///
/// Each line runs from its own low to its own high, so what moved together shows at a glance; the key
/// under the plot (``SeriesKey``) holds the real values in the person's units, the newest or those at the
/// moment selected, and tapping one brings its series forward. A finger on the plot, or VoiceOver's swipe
/// up or down on it, selects the moment.
///
/// The callout stands under the key rather than over the lines, as the key says the values: what started
/// then, × and "Add a migraine here".
struct AllWeatherPanel: View {
    /// The charts whose weather the plot draws.
    let charts: PressureCharts
    /// The person's sleep and heart rate variability over the charts' period, or nil without either.
    let health: HistoryHealth?
    /// The entries of the period the plot marks.
    let marks: PainMarks
    /// When the earliest entry in the period started, of any kind, whatever the filter shows, which
    /// the whole history's span reaches back to.
    let firstEntry: Date?
    /// The moment selected on the screen's lines, or nil while none is.
    let selected: PressureMoment?
    /// The haptics the scrub has called for, which the feedback plays on each change of.
    let pulse: TimelineScrub.Pulse
    // The locale, calendar and time zone come from the formatter, as in PressureTimelinePanel.
    /// How the moment selected is written and said.
    let formatter: MomentFormatter
    /// The series the person brought forward, or nil while all are at full strength; one the period holds
    /// nothing of is as none.
    @Binding var forward: OverlaidSeries?
    /// Moves the selection by what the person did on the plot.
    let scrub: (TimelineScrub.Action) -> Void
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    /// The callout of the moment selected, or of the migraine just added there, under the key, or nil
    /// while there is neither.
    let callout: ChartCallout?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var partSpacing

    var body: some View {
        let weather = charts.series(in: formatter.locale)
        let span = span(of: weather)
        let grain = LineGrain(of: DateInterval(start: span.domain.lowerBound, end: max(charts.interval.end, span.domain.lowerBound)))
        let plot = OverlaidPlot(
            weather: weather.map { $0.averaged(by: grain) },
            health: health?.series(over: charts.period) ?? [],
            domain: span.domain
        )
        VStack(alignment: .leading, spacing: partSpacing) {
            VStack(alignment: .leading, spacing: lineSpacing) {
                AllWeatherHeader(time: time(weather))
                InlineNote(plot.drawn.isEmpty ? "Nothing to chart for this period yet." : caption(weather, grain: grain))
                    // The plot and the key say it, but for a chart with nothing in it.
                    .accessibilityHidden(!plot.drawn.isEmpty)
            }
            if !plot.drawn.isEmpty {
                VStack(alignment: .leading, spacing: lineSpacing) {
                    chart(plot, span: span)
                    if dynamicTypeSize.isAccessibilitySize {
                        TimelineEnds(span: span)
                    }
                }
                SeriesKey(entries: entries(weather, health: plot.health), forward: $forward)
            }
            if let callout {
                callout
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(trigger: pulse) { _, new in
            new.feedback.map(\.sensoryFeedback)
        }
    }

    private func chart(_ plot: OverlaidPlot, span: TimelineSpan) -> some View {
        let shown = forward.flatMap { plot.drawn.contains($0) ? $0 : nil }
        return OverlaidChart(
            plot: plot,
            span: span,
            marks: marks,
            forward: shown,
            extremes: shown.flatMap { extremes(of: $0, in: plot) },
            spoken: spoken(plot),
            audioGraph: audioGraph(plot, span: span),
            selected: selected,
            scrub: scrub,
            addMigraine: addMigraine
        )
    }

    // The forecast said here once, over every value in the key.
    /// When the values in the key are from, beside the title: "Latest: Dec 15, 3:00 – 4:00 PM", the moment
    /// selected, or "Forecast: Dec 16, 3:00 – 4:00 PM"; nil while there is none.
    private func time(_ weather: [WeatherSeries]) -> String? {
        selected.map { $0.isForecast ? "Forecast: \(formatter.compactTime(of: $0))" : formatter.compactTime(of: $0) }
            ?? newest(of: weather).map { "Latest: \(formatter.compactTime(of: $0))" }
    }

    /// The hour of the newest value among the lines, or nil when none has one.
    private func newest(of weather: [WeatherSeries]) -> DateInterval? {
        weather.compactMap(\.latest?.interval).max { $0.end < $1.end }
    }

    // Short enough for one line on an iPhone at the default size, so the key under the plot stays on the
    // screen. The dashes are the forecast's by the word on the plot, which the accessibility sizes have
    // no room for there.
    /// How to read the plot, in words under the header: what a line's height says, what the dashes are
    /// where the plot doesn't, and what the upright lines are while there are any.
    private func caption(_ weather: [WeatherSeries], grain: LineGrain) -> String {
        let isLabelled = !dynamicTypeSize.isAccessibilitySize || weather.allSatisfy(\.forecast.isEmpty)
        let forecast = isLabelled ? nil : "Dashed: forecast."
        let pain = marks.marked.isEmpty ? nil : marks.distinguishesKinds ? "Upright: pain." : "Upright: migraines."
        let lines = switch grain {
        case .asRead: "Each line spans its low to high."
        case .day: "Daily averages, each low to high."
        case .week: "Weekly averages, each low to high."
        }
        return [lines, forecast, pain].compactMap(\.self).joined(separator: " ")
    }

    /// The times the plot spans: the period's, and the forecast's past it while any line has one.
    private func span(of weather: [WeatherSeries]) -> TimelineSpan {
        TimelineSpan(
            firstPoint: weather.compactMap(\.segments.first?.first?.time).min(),
            period: charts.period,
            interval: charts.interval(drawing: weather.contains { !$0.forecast.isEmpty }),
            firstEntry: firstEntry,
            locale: formatter.locale,
            calendar: formatter.calendar,
            timeZone: formatter.timeZone
        )
    }
}

// The key's entries.
extension AllWeatherPanel {
    private func entries(_ weather: [WeatherSeries], health: [HealthSeries]) -> [SeriesKey.Entry] {
        let newest = newest(of: weather)
        return weather.map { entry($0, newest: newest) } + health.map { series in
            SeriesKey.Entry(
                series: .health(series.quantity),
                value: formatter.value(of: series, at: selected),
                time: formatter.time(of: series, at: selected),
                spoken: selected.map { formatter.spoken(series, at: $0) } ?? formatter.summary(of: series),
                isDrawn: true
            )
        }
    }

    private func entry(_ series: WeatherSeries, newest: DateInterval?) -> SeriesKey.Entry {
        SeriesKey.Entry(
            series: .weather(series.quantity),
            value: series.isEmpty ? "No data" : value(of: series),
            time: olderTime(of: series, than: newest),
            spoken: series.isEmpty ? series.nothingToChart : selected.map { formatter.spoken(series.quantity, at: $0) } ?? series.summary,
            isDrawn: !series.isEmpty
        )
    }

    /// The series' value at the moment selected, or its newest while none is.
    private func value(of series: WeatherSeries) -> String {
        selected.map { formatter.value(of: series.quantity, at: $0) } ?? series.latest?.written ?? "No reading"
    }

    // The air's newest hour can come before the weather's, and a value under a later hour's heading
    // would pass for that hour's. By when each ends: over the whole history one line's moments can be
    // longer than another's, so of two that hold the same hour one starts first.
    /// When the series' newest value was, while no moment is selected and it is older than `newest`,
    /// the one the header names; nil otherwise.
    private func olderTime(of series: WeatherSeries, than newest: DateInterval?) -> String? {
        guard selected == nil, let latest = series.latest, let newest, latest.interval.end < newest.end else { return nil }
        return formatter.compactTime(of: latest.interval)
    }
}

// What the plot writes and says.
extension AllWeatherPanel {
    /// The lowest and highest of `series` in words, or nil while it has none.
    private func extremes(of series: OverlaidSeries, in plot: OverlaidPlot) -> OverlaidChartOverlay.Extremes? {
        plot.extremes(of: series).map { extremes in
            func written(_ value: Double) -> String {
                switch series {
                case .weather(let quantity): plot.weather.first { $0.quantity == quantity }?.written(value) ?? ""
                case .health(let quantity): quantity.written(value, locale: formatter.locale)
                }
            }
            // No figure for the foot of the sleep's bars, which is no night's.
            let low = series == .health(.sleep) ? nil : "Low \(written(extremes.lowerBound))"
            return OverlaidChartOverlay.Extremes(low: low, high: "High \(written(extremes.upperBound))")
        }
    }

    // At rest the newest values alone: each series' whole summary is its entry's in the key, and all of
    // them in a row would take a minute to hear.
    /// What VoiceOver says of the plot: the moment selected with every value in it, or each series'
    /// newest value, and what is marked.
    private func spoken(_ plot: OverlaidPlot) -> String {
        if let selected { return formatter.spokenWeather(selected, health: plot.health) }
        let weather = plot.weather.compactMap { series in series.latest.map { "\(series.spokenName) \($0.spoken)." } }
        let health = plot.health.compactMap { series in
            series.marks.last.map { "\(series.quantity.title) \(series.quantity.spoken($0.value, locale: formatter.locale))." }
        }
        let forecast = plot.weather.allSatisfy(\.forecast.isEmpty) ? [] : ["Then the forecast."]
        return (["Latest:"] + weather + health + forecast + [marks.spoken(in: formatter.locale)]).joined(separator: " ")
    }

    private func audioGraph(_ plot: OverlaidPlot, span: TimelineSpan) -> OverlaidAudioGraph {
        let lines = plot.weather.flatMap { series in
            [
                (series.spokenName, series.segments.flatMap(\.self)),
                ("Forecast \(series.quantity.title.lowercased())", series.forecast)
            ].map { name, points in
                OverlaidAudioGraph.Series(name: name, isContinuous: true, points: points.map { point in
                    OverlaidAudioGraph.Point(
                        time: point.time, height: plot.height(of: point.value, in: .weather(series.quantity)), spoken: series.spokenValue(point.value)
                    )
                })
            }
        }
        let marks = plot.health.map { series in
            OverlaidAudioGraph.Series(name: series.quantity.title, isContinuous: false, points: series.points.map { point in
                OverlaidAudioGraph.Point(
                    time: point.time,
                    height: plot.height(of: point.value, in: .health(series.quantity)),
                    spoken: series.quantity.spoken(point.value, locale: formatter.locale)
                )
            })
        }
        let summaries = plot.weather.filter { !$0.isEmpty }.map { "\($0.spokenName): \($0.summary)" }
            + plot.health.map { "\($0.quantity.title): \(formatter.summary(of: $0))" }
        return OverlaidAudioGraph(
            series: (lines + marks).filter { !$0.points.isEmpty },
            title: "All weather over time, \(charts.period.span)",
            summary: summaries.joined(separator: " "),
            timeStyle: span.timeStyle
        )
    }
}
