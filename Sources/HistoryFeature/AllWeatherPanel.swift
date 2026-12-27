import DesignSystem
import PressureTimelineModule
import SwiftUI

/// The weather's sea-level pressure, temperature and humidity and the US Air Quality Index over the
/// history screen's period, in four bands one above the other over one time axis: how the weather
/// moved together around each entry.
///
/// Each band has its name and its value over it, the newest, or the one at the moment selected
/// ("Forecast: 52°F" in the forecast's hours), and an axis of its own in the person's units; the times
/// are written once, under the last band drawn. The forecast's shade, the entries' marks and the
/// moment's rule run through every band (``AllWeatherMarks``). A band with nothing in the period says
/// so in its place.
///
/// A finger on any band, or VoiceOver's swipe up or down on it, selects the moment on every band.
/// Each band is one element for VoiceOver: what its line holds, or, once a moment is selected, the
/// moment's time, the band's own value there, the other three and what started then.
///
/// The callout stands under the bands rather than over them, as each value is read off its band's
/// label: what started then, × and "Add a migraine here".
struct AllWeatherPanel: View {
    /// The charts whose weather the bands draw.
    let charts: PressureCharts
    /// The entries of the period the bands mark.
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
    /// Moves the selection by what the person did on a band.
    let scrub: (TimelineScrub.Action) -> Void
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    /// The callout of the moment selected, or of the migraine just added there, under the bands, or
    /// nil while there is neither.
    let callout: ChartCallout?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var bandSpacing

    var body: some View {
        let bands = charts.bands(in: formatter.locale)
        let span = span(of: bands)
        VStack(alignment: .leading, spacing: lineSpacing) {
            ChartHeader(title: "All weather", reading: headerReading(bands))
            if let caption = caption(bands) {
                InlineNote(caption)
                    .accessibilityHidden(true)
            }
            stack(bands, span: span)
            if dynamicTypeSize.isAccessibilitySize, bands.contains(where: { !$0.isEmpty }) {
                TimelineEnds(span: span)
            }
            if let callout {
                callout
                    .padding(.top, .withinItem)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(trigger: pulse) { _, new in
            new.feedback.map(\.sensoryFeedback)
        }
    }

    private func stack(_ bands: [WeatherBand], span: TimelineSpan) -> some View {
        let newest = newest(of: bands)
        let lastDrawn = bands.last { !$0.isEmpty }?.quantity
        return VStack(alignment: .leading, spacing: bandSpacing) {
            ForEach(bands, id: \.quantity) { band in
                VStack(alignment: .leading, spacing: lineSpacing) {
                    WeatherBandLabel(title: band.quantity.title, value: value(of: band), time: olderTime(of: band, than: newest))
                        // The plot says it, but for a band with none.
                        .accessibilityHidden(!band.isEmpty)
                    if band.isEmpty {
                        Text(band.nothingToChart)
                            .font(.footnoteRegular)
                            .foregroundStyle(Color.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .bandWords()
                    } else {
                        WeatherBandChart(
                            band: band,
                            span: span,
                            period: charts.period,
                            showsTimes: band.quantity == lastDrawn,
                            spoken: spoken(band),
                            selected: selected,
                            scrub: scrub,
                            addMigraine: addMigraine
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .coordinateSpace(.named(BandFramesKey.space))
        .backgroundPreferenceValue(BandFramesKey.self, alignment: .topLeading) { frames in
            if let plots = frames.plots {
                AllWeatherMarks(
                    plots: plots,
                    words: frames.words,
                    domain: span.domain,
                    forecastStart: bands.compactMap(\.forecast.first?.time).min(),
                    marks: marks,
                    selected: selected
                )
            }
        }
        // The symbols stand over the first band, so room for them, or they'd cover the caption.
        .padding(.top, marks.distinguishesKinds ? AllWeatherMarks.symbolSize + lineSpacing : 0)
    }

    /// What the band's label shows: its value at the moment selected, or its newest, or nil while it
    /// has neither.
    private func value(of band: WeatherBand) -> String? {
        guard !band.isEmpty else { return nil }
        return selected.map { formatter.value(of: band.quantity, at: $0) } ?? band.latest?.written
    }

    // The air's newest hour can come before the weather's, and a value under a later hour's heading
    // would pass for that hour's. By when each ends: over the whole history one line's moments can be
    // longer than another's, so of two that hold the same hour one starts first.
    /// When the band's newest value was, while no moment is selected and it is older than `newest`,
    /// the one the header names; nil otherwise.
    private func olderTime(of band: WeatherBand, than newest: DateInterval?) -> String? {
        guard selected == nil, let latest = band.latest, let newest, latest.interval.end < newest.end else { return nil }
        return formatter.compactTime(of: latest.interval)
    }

    /// The hour of the newest value among the bands, or nil when none has one.
    private func newest(of bands: [WeatherBand]) -> DateInterval? {
        bands.compactMap(\.latest?.interval).max { $0.end < $1.end }
    }

    /// What the header shows under the title: when the values are from; nil while there is none.
    private func headerReading(_ bands: [WeatherBand]) -> ChartHeader.Reading? {
        let time = selected.map { formatter.time(of: $0) } ?? newest(of: bands).map { "Latest: \(formatter.time(of: $0))" }
        return time.map { ChartHeader.Reading(value: nil, time: $0) }
    }

    /// What VoiceOver says of `band`: the moment selected, its own value first, or what its line holds
    /// and what is marked.
    private func spoken(_ band: WeatherBand) -> String {
        selected.map { formatter.spokenWeather($0, startingWith: band.quantity) } ?? "\(band.summary) \(marks.spoken(in: formatter.locale))"
    }

    /// What the dashes are, in words under the header: the forecast while it shows and the marks while
    /// there are any; nil with neither.
    private func caption(_ bands: [WeatherBand]) -> String? {
        let forecast = bands.allSatisfy(\.forecast.isEmpty) ? nil : "Dashed: the forecast"
        let parts = [forecast, marks.caption].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    /// The times every band spans: the period's, and the forecast's past it while any band has one.
    private func span(of bands: [WeatherBand]) -> TimelineSpan {
        TimelineSpan(
            firstPoint: bands.compactMap(\.segments.first?.first?.time).min(),
            period: charts.period,
            interval: charts.interval(drawing: bands.contains { !$0.forecast.isEmpty }),
            firstEntry: firstEntry,
            locale: formatter.locale,
            calendar: formatter.calendar,
            timeZone: formatter.timeZone
        )
    }
}

/// The row over a band: its name and its value, on one line, one over the other at the accessibility
/// sizes, with when the value was where that isn't the hour the header names.
struct WeatherBandLabel: View {
    /// The band's name: "Temperature".
    let title: String
    /// The value with its unit: "52°F", "Forecast: 52°F", "No reading"; nil for a band with none.
    let value: String?
    /// When the value was, or nil when the header says it.
    let time: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var wordSpacing

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: wordSpacing))
        layout {
            Text(title)
                .font(.footnoteRegular)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let value {
                Text(value)
                    .font(.bodyEmphasized.monospacedDigit())
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("weatherBandValue")
            }
            if let time {
                Text(time)
                    .font(.footnoteRegular.monospacedDigit())
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("weatherBandTime")
            }
        }
        .padding(.trailing, .withinItem)
        .bandWords()
    }
}
