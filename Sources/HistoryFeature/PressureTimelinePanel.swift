import AllWeatherChart
import BarometerService
import DesignSystem
import PressureTimelineModule
import PressureUnits
import SwiftUI

/// One source's pressure over the history screen's period, under a header that shows its newest
/// pressure, or the pressure at the moment selected, as a line over a soft fill, going on dashed
/// over the forecast's hours in a shaded span labelled "Forecast" when it has a forecast, with a
/// dashed upright line at the start of each entry logged in the period that the filter shows, in its
/// kind's color, while the marks are shown; or, under the same title, a sentence saying the period
/// holds no reading of the source.
///
/// The line breaks where the history has a gap, and a point with no neighbor shows as a dot. While it has a
/// break, or is the barometer's, a button (ⓘ) after the title shows how to read it
/// (``/AllWeatherChart/ChartLegend``) between the caption and the chart, until tapped again. A
/// finger dragged along the chart selects the moment under it, which a solid upright line marks and
/// the header shows; lifting the finger keeps it selected.
///
/// VoiceOver reads the chart as one element: its name and period, then the range of pressures and
/// how many of each kind are marked, that they're hidden, or that they can't be shown when the log
/// isn't read; or, once a moment is selected, the moment. Swiping up or down steps the selection
/// a moment on or back, a custom action adds a migraine at the moment selected, and the chart plays
/// as an Audio Graph.
struct PressureTimelinePanel: View {
    /// The line to draw.
    let timeline: PressureTimeline
    /// The forecast's line where this one stops, drawn dashed, or `nil` for a line with none.
    let forecast: PressureTimeline?
    /// The period the line covers, which VoiceOver names.
    let period: HistoryPeriod
    /// The span of time the chart spans: the period's when it was read, and the forecast's past it
    /// while one shows.
    let interval: DateInterval
    /// The entries of the period the chart marks; while they aren't known none is marked and
    /// VoiceOver says they can't be shown.
    let marks: PainMarks
    /// When the earliest entry in the period started, of any kind, whatever the filter shows, which
    /// the whole history's span reaches back to.
    let firstEntry: Date?
    /// The moment selected on the screen's lines, or nil while none is.
    let selected: PressureMoment?
    // On the chart, which is there while a finger drags, rather than on the callout, which shows
    // only once it lifts.
    /// The haptics the scrub has called for, which the feedback plays on each change of: a light tick
    /// for a move into another moment, a stronger tap for one holding a migraine or a break in a
    /// line. It changes only under a finger, so nothing plays when VoiceOver steps or the selection
    /// is cleared.
    let pulse: TimelineScrub.Pulse
    // The locale, calendar, time zone and device the words are written for come from the formatter,
    // which the screen made from its environment, rather than from @Environment here: ViewInspector
    // builds a child view outside SwiftUI, where an @Environment property holds the host's value only
    // when the library's byte-pattern injection finds exactly one match in the struct's bytes; when
    // it doesn't, the property reads the simulator's.
    /// How VoiceOver says the moment selected, and the locale, calendar, time zone and device the
    /// chart's words are written for.
    let formatter: MomentFormatter
    /// Moves the selection by what the person did on the chart.
    let scrub: (TimelineScrub.Action) -> Void
    /// The time the lines' selection stands at, as the screen holds it whenever it is asked, which a
    /// finger on the chart moves.
    let selection: Binding<Date?>
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    /// The callout of the moment selected, or of the migraine just added there, over the chart, or nil
    /// while there is neither.
    let callout: ChartCallout?
    /// Whether the legend shows, while there is anything to explain.
    @Binding var showsLegend: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var lineSpacing

    private var locale: Locale { formatter.locale }
    private var calendar: Calendar { formatter.calendar }
    private var timeZone: TimeZone { formatter.timeZone }
    private var barometerIsOnThisDevice: Bool { formatter.barometerIsOnThisDevice }
    private var deviceName: String { formatter.deviceName }

    var body: some View {
        let legend = ChartLegendWords(timeline)
        let legendButton = legend.map { _ in ChartLegendButton(isOpen: $showsLegend) }
        VStack(alignment: .leading, spacing: lineSpacing) {
            ChartHeader(
                title: timeline.source.chartTitle(barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName),
                reading: headerReading,
                legendButton: legendButton
            )
            if timeline.segments.isEmpty {
                Text(timeline.source.nothingToChart(barometerIsOnThisDevice: barometerIsOnThisDevice))
                    .font(.bodyRegular)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                InlineNote(caption)
                    .accessibilityHidden(true)
                if let legend, showsLegend {
                    ChartLegend(legend)
                        .padding(.vertical, .withinItem)
                        .transition(.opacity)
                }
                chart
                    // Over the ends written under it, so a callout taller than the chart covers them.
                    .zIndex(1)
                if dynamicTypeSize.isAccessibilitySize {
                    TimelineEnds(span: span)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(trigger: pulse) { _, new in
            new.feedback.map(\.sensoryFeedback)
        }
    }

    private var chart: TimelineChart {
        TimelineChart(
            segments: timeline.chartPoints(in: timeline.unit),
            forecast: forecastPoints,
            valueTitle: "Pressure",
            valueStyle: .pressure(timeline.unit, locale),
            name: timeline.source.spokenName(barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName),
            summary: summary,
            span: span,
            period: period,
            marks: marks,
            selected: selected,
            formatter: formatter,
            identifier: timeline.source.timelineIdentifier,
            scrub: scrub,
            selection: selection,
            addMigraine: addMigraine,
            callout: callout
        )
    }

    // The weather's row in a moment still to come holds the forecast's pressure, as the callout's does.
    /// What the header shows: the pressure at the moment selected, or the line's newest with when it
    /// was; nil while the line has no point.
    private var headerReading: ChartHeader.Reading? {
        if let selected {
            let shown = timeline.source == .weather && selected.isForecast ? PressureSource.forecast : timeline.source
            let reading = selected.readings.first { $0.source == shown }
            return ChartHeader.Reading(value: reading.map(formatter.pressure(of:)) ?? "No reading", time: formatter.time(of: selected))
        }
        guard let latest = timeline.segments.last?.points.last else { return nil }
        let pressure = latest.pressure.converted(to: timeline.unit.dimension).formatted(style)
        let interval = DateInterval(start: latest.time, duration: timeline.bucketWidth)
        return ChartHeader.Reading(value: "\(pressure.digits) \(pressure.symbol)", time: "Latest: \(formatter.time(of: interval))")
    }

    /// Steps the selection a moment on for VoiceOver's swipe up, or back for its swipe down.
    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        direction.step(scrub)
    }

    /// The forecast's points as the chart draws them, from this line's last point when the forecast
    /// follows on from it; none without a forecast.
    private var forecastPoints: [TimelinePoint] {
        (forecast?.chartPoints(in: timeline.unit).flatMap(\.self) ?? [])
            .going(onFrom: timeline.chartPoints(in: timeline.unit).last?.last, every: timeline.bucketWidth)
    }

    /// What the chart draws, in words under its title: the unit, that a point is an average of hours when
    /// it is, the forecast while it shows, and the marks while there are any.
    private var caption: String {
        let unit = "Pressure in \(timeline.unit.dimension.symbol)"
        let forecast = forecastPoints.isEmpty ? nil : "Dashed: the forecast"
        return [unit, averages, forecast, marks.caption].compactMap(\.self).joined(separator: ". ")
    }

    /// What each point is an average of, or nil for a line by the hour or finer.
    private var averages: String? {
        PointAverage(over: timeline.bucketWidth)?.words
    }

    /// The times the chart spans, and how it writes them.
    private var span: TimelineSpan {
        TimelineSpan(
            firstPoint: timeline.segments.first?.points.first?.time,
            period: period,
            interval: interval,
            firstEntry: firstEntry,
            locale: locale,
            calendar: calendar,
            timeZone: timeZone
        )
    }

    /// How the axis and VoiceOver write a pressure: the timeline's unit, the screen's locale.
    private var style: PressureFormatStyle {
        .pressure(in: timeline.unit).locale(locale)
    }

    /// What VoiceOver says the chart shows: "From 29.80 to 30.12 inches of mercury. 3 migraines
    /// marked.", with the forecast's range after the line's while one shows ("… Then the forecast,
    /// from 29.70 to 29.95 inches of mercury. …"), "All at 29.92 inches of mercury. No migraines in this period.", "... Migraines
    /// hidden.", or "... Migraines can't be shown right now." (with another kind logged, "...
    /// Headaches can't be shown right now." for the kind picked, or "... Your pain log can't be
    /// shown right now."); first what each point is an average of when it is: "2-hour averages."
    private var summary: String {
        guard let range = timeline.pressureRange else {
            return ""
        }
        let lowest = range.lowerBound.formatted(style)
        let highest = range.upperBound.formatted(style)
        let pressures = lowest == highest
            ? "All at \(lowest.spoken)."
            : "From \(lowest.digits) to \(highest.spoken)."
        let forecast = forecastPoints.isEmpty ? nil : "Then the forecast, \(forecastSpoken)."
        return [averages.map { "\($0)." }, pressures, forecast, marks.spoken(in: locale)].compactMap(\.self).joined(separator: " ")
    }

    /// The forecast's range in words, "from 29.70 to 29.95 inches of mercury", or "at 29.92 inches of
    /// mercury" when it holds one pressure.
    private var forecastSpoken: String {
        let range = forecast?.pressureRange
        guard let range else { return "" }
        let lowest = range.lowerBound.formatted(style)
        let highest = range.upperBound.formatted(style)
        return lowest == highest ? "at \(lowest.spoken)" : "from \(lowest.digits) to \(highest.spoken)"
    }
}

extension PressureSource {
    // The histogram panel's titles, written again here rather than shared, since each panel's words
    // are its own to change. Only this panel says when a source has nothing to chart. The forecast
    // goes on the weather's panel, never one of its own, so no panel shows the forecast's words.
    // An iPhone's barometer keeps "phone", as people say it. Another device with a barometer, an
    // iPad, charts its own readings and the iPhone's synced ones, the iPhone's standing in a minute
    // both read, so the title names both rather than claim the line is the iPad's alone; on an
    // iPhone an iPad's minutes are the exception, read only while the iPhone read none.
    /// The chart's title: "Weather, sea level", "Your phone's barometer" (on an iPad, "Barometer,
    /// from your iPad and iPhone"), or on a device with no barometer of its own, "Barometer, from your iPhone".
    fileprivate func chartTitle(barometerIsOnThisDevice: Bool, deviceName: String) -> String {
        switch self {
        case .weather: "Weather, sea level"
        case .barometer where !barometerIsOnThisDevice: "Barometer, from your iPhone"
        case .barometer where deviceName == "iPhone": "Your phone's barometer"
        case .barometer: "Barometer, from your \(deviceName) and iPhone"
        case .forecast: "Forecast, sea level"
        }
    }

    /// The chart's name as VoiceOver says it: "Weather sea-level pressure", "Phone barometer
    /// pressure" (on an iPad, "Barometer pressure from your iPad and iPhone"), or "Barometer pressure from your iPhone".
    fileprivate func spokenName(barometerIsOnThisDevice: Bool, deviceName: String) -> String {
        switch self {
        case .weather: "Weather sea-level pressure"
        case .barometer where !barometerIsOnThisDevice: "Barometer pressure from your iPhone"
        case .barometer where deviceName == "iPhone": "Phone barometer pressure"
        case .barometer: "Barometer pressure from your \(deviceName) and iPhone"
        case .forecast: "Forecast sea-level pressure"
        }
    }

    /// What the panel says in place of a chart when the period holds no reading of the source.
    fileprivate func nothingToChart(barometerIsOnThisDevice: Bool) -> String {
        switch self {
        case .weather: "No weather data for this period yet."
        case .barometer:
            barometerIsOnThisDevice
                ? "No barometer readings in this period. The app reads the barometer while it's open."
                : "No barometer readings from your iPhone in this period. Your iPhone reads its barometer while the app is open on it."
        case .forecast: "No forecast for this period."
        }
    }

    /// The chart's accessibility identifier, which tests find it by.
    fileprivate var timelineIdentifier: String {
        switch self {
        case .weather: "weatherTimeline"
        case .barometer: "barometerTimeline"
        case .forecast: "forecastTimeline"
        }
    }
}
