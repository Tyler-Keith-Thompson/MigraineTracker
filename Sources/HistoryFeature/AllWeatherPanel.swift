import DesignSystem
import PressureTimelineModule
import SwiftUI

/// Everything the history holds around each entry in one plot: the weather's sea-level pressure,
/// temperature and humidity and the US Air Quality Index as lines over each other, and, while the person
/// shares them in Health and the period holds some, their sleep and heart rate variability
/// (``OverlaidChart``).
///
/// The barometer's line joins them on the pressure's scale only where it moved differently from the
/// weather for hours (``BarometerSeries``).
///
/// Each line runs from its own low to its own high, so what moved together shows at a glance; the key
/// under the plot (``SeriesKey``) holds the real values in the person's units, the newest or those at the
/// moment selected, and tapping one brings its series forward. A finger on the plot, or VoiceOver's swipe
/// up or down on it, selects the moment.
///
/// A callout over the plot, on the half away from the moment, says what started then, with × and "Add a
/// migraine here"; the key says the values and the header the time.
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
    /// The time the lines' selection stands at, as the screen holds it whenever it is asked, which a
    /// finger on the chart moves.
    let selection: Binding<Date?>
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    /// The callout of the moment selected, or of the migraine just added there, over the plot, or
    /// nil while there is neither.
    let callout: ChartCallout?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var partSpacing
    // Kept while the moment moves, which nothing it holds depends on.
    @State private var remembered = Remembered<AllWeatherDrawing.Inputs, AllWeatherDrawing>()

    var body: some View {
        let drawing = remembered.output(of: inputs, AllWeatherDrawing.init)
        let (weather, plot, span) = (drawing.weather, drawing.plot, drawing.span)
        VStack(alignment: .leading, spacing: partSpacing) {
            VStack(alignment: .leading, spacing: lineSpacing) {
                AllWeatherHeader(time: time(weather))
                InlineNote(plot.drawn.isEmpty ? "Nothing to chart for this period yet." : caption(drawing))
                    // The plot and the key say it, but for a chart with nothing in it.
                    .accessibilityHidden(!plot.drawn.isEmpty)
            }
            if !plot.drawn.isEmpty {
                VStack(alignment: .leading, spacing: lineSpacing) {
                    chart(drawing)
                        // Over the ends written under it, and with the outer one over the key, so a
                        // callout taller than the plot covers them.
                        .zIndex(1)
                    if dynamicTypeSize.isAccessibilitySize {
                        TimelineEnds(span: span)
                    }
                }
                .zIndex(1)
                SeriesKey(entries: entries(weather, plot: plot), forward: $forward)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(trigger: pulse) { _, new in
            new.feedback.map(\.sensoryFeedback)
        }
    }

    /// What the plot's lines, averages and Health data are worked out from, which no moment is in.
    var inputs: AllWeatherDrawing.Inputs {
        AllWeatherDrawing.Inputs(
            charts: charts, health: health, firstEntry: firstEntry,
            locale: formatter.locale, calendar: formatter.calendar, timeZone: formatter.timeZone
        )
    }

    private func chart(_ drawing: AllWeatherDrawing) -> some View {
        let plot = drawing.plot
        let shown = forward.flatMap { plot.drawn.contains($0) ? $0 : nil }
        return OverlaidChart(
            plot: plot,
            content: drawing.content,
            span: drawing.span,
            marks: marks,
            forward: shown,
            extremes: shown.flatMap { extremes(of: $0, in: plot) },
            spoken: spoken(plot),
            audioGraph: AllWeatherAudioGraph(plot: plot, period: charts.period, timeStyle: drawing.span.timeStyle, formatter: formatter),
            selected: selected,
            scrub: scrub,
            selection: selection,
            addMigraine: addMigraine,
            callout: callout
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
    private func caption(_ drawing: AllWeatherDrawing) -> String {
        let weather = drawing.weather
        let isLabelled = !dynamicTypeSize.isAccessibilitySize || weather.allSatisfy(\.forecast.isEmpty)
        let forecast = isLabelled ? nil : "Dashed: forecast."
        let pain = marks.marked.isEmpty ? nil : marks.distinguishesKinds ? "Upright: pain." : "Upright: migraines."
        let lines = switch (drawing.grain, drawing.plot.barometer == nil) {
        case (.asRead, true): "Each line spans its low to high."
        case (.day, true): "Daily averages, each low to high."
        case (.week, true): "Weekly averages, each low to high."
        case (.asRead, false): "Barometer on pressure's scale."
        case (.day, false): "Daily averages. Barometer on pressure's scale."
        case (.week, false): "Weekly averages. Barometer on pressure's scale."
        }
        return [lines, forecast, pain].compactMap(\.self).joined(separator: " ")
    }
}

// The key's entries.
extension AllWeatherPanel {
    private func entries(_ weather: [WeatherSeries], plot: OverlaidPlot) -> [SeriesKey.Entry] {
        let newest = newest(of: weather)
        let lines = weather.flatMap { series in
            [entry(series, newest: newest)]
                + (series.quantity == .pressure ? plot.barometer.map { [entry($0, newest: newest)] } ?? [] : [])
        }
        return lines + plot.health.map { series in
            SeriesKey.Entry(
                series: .health(series.quantity),
                value: formatter.value(of: series, at: selected),
                time: formatter.time(of: series, at: selected),
                usual: formatter.usual(of: series, at: selected),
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

    // Dated only when it is from before the hour the header names: its points are minutes apart, so one
    // of that hour ends before the hour does.
    private func entry(_ barometer: BarometerSeries, newest: DateInterval?) -> SeriesKey.Entry {
        let latest = barometer.latest.interval
        let isOlder = selected == nil && newest.map { latest.end <= $0.start } ?? false
        return SeriesKey.Entry(
            series: .barometer,
            value: selected.map(formatter.barometerValue(at:)) ?? barometer.latest.written,
            time: isOlder ? formatter.compactTime(of: latest) : nil,
            spoken: selected.map(formatter.spokenBarometer(at:)) ?? barometer.summary,
            isDrawn: true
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
                case .barometer: plot.barometer?.written(value) ?? ""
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
        if let selected { return formatter.spokenWeather(selected, showsBarometer: plot.barometer != nil, health: plot.health) }
        let weather = plot.weather.compactMap { series in series.latest.map { "\(series.spokenName) \($0.spoken)." } }
        let barometer = plot.barometer.map { ["\(formatter.spokenBarometer) \($0.latest.spoken). It moved differently from the weather."] } ?? []
        let health = plot.health.compactMap { series in
            series.marks.last.map { "\(series.quantity.title) \(series.quantity.spoken($0.value, locale: formatter.locale))." }
        }
        let forecast = plot.weather.allSatisfy(\.forecast.isEmpty) ? [] : ["Then the forecast."]
        return (["Latest:"] + weather + barometer + health + forecast + [marks.spoken(in: formatter.locale)]).joined(separator: " ")
    }
}
