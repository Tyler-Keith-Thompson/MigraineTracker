import AllWeatherChart
import DesignSystem
import Foundation
import MigraineLog
import OptionalFeatures
import PressureTimelineModule
import SwiftUI

/// The history screen's charts: one chart at a time, picked by chips ("Pressure", "Barometer",
/// "Temperature", "Humidity", "Air"), under a header that shows its newest value or the value at the
/// moment selected, with the entries of the period the filter shows marked, behind a button that
/// hides the marks or shows them again, and the key to the marks under the chart once they mark a
/// kind other than a migraine; then, under "Time at each pressure", closed until opened, each
/// source's histogram; or a sentence when the history can't be read.
///
/// A callout over the chart's plot, on the half away from the moment, shows the moment selected
/// while a finger scrubs and holds it once the finger lifts or VoiceOver steps to it, with its button
/// that adds a migraine at the moment. Once that button is tapped, the callout that says the
/// migraine was added stands in its place while the rule stays at the moment, and the toggles for
/// what came before it follow the chart.
///
/// While the person tries it, a chip before the others, "All weather", lays the weather's four and the
/// person's sleep and heart rate variability over each other in one plot (``AllWeatherPanel``).
///
/// A series with no readings in the period says so in place of its line and has no histogram; the
/// barometer's chip shows only on a device with a barometer or while the period holds its readings
/// from another device. The histograms' heading shows only while a histogram has a bar. The marks'
/// button shows only while a line has a point to draw and the migraines are known.
///
/// In a regular width, such as a full-screen iPad's, below the accessibility text sizes, the two
/// histograms stand side by side.
struct PressureChartsSection<Adding: View>: View {
    /// What the charts show.
    let pressure: HistoryView.PressureState
    /// The person's sleep and heart rate variability, which all the weather's chart shows too, or nil
    /// without either.
    let health: HistoryHealth?
    /// Every entry the person logged that the filter shows, in any order, or nil while they aren't
    /// known (the log is being read, or couldn't be); those in the charts' period are marked, each
    /// by its kind, and the callout names the kind of each in the moment selected.
    let entries: [MigraineEntry]?
    /// When every entry in the log started, whatever the filter shows, or nil while they aren't
    /// known; the whole history's lines reach back to the earliest, so they span the same time
    /// whichever kind is picked.
    let loggedStarts: [Date]?
    /// Which kinds the filter shows, which the marks' and the callout's words follow.
    let filter: PainKindFilter
    /// Whether the log holds a kind other than a migraine, in or out of the period.
    let logHoldsOtherKinds: Bool
    /// Whether the line charts mark the migraines.
    @Binding var showsMigraines: Bool
    /// The chart the person picked, kept across periods.
    @Binding var series: HistorySeries
    /// The series the person brought forward on the chart of all the weather, or empty while none is.
    @Binding var forwardSeries: Set<OverlaidSeries>
    /// Whether how to read the chart shows, on each that has something to explain.
    @Binding var showsLegend: Bool
    /// Whether the histograms show, under their heading.
    @Binding var showsHistograms: Bool
    /// Whether the callout's "All readings" is open.
    @Binding var showsAllReadings: Bool
    /// Whether the callout of the moment selected shows over the chart: false once its "Add a
    /// migraine here" was tapped, until the person scrubs or picks another moment.
    let showsCallout: Bool
    /// What the screen says about the migraine just added, over the chart while the moment's
    /// callout doesn't show, or nil while it says nothing.
    let added: AddedMigraineCallout?
    /// Moves the selection on the lines by what the person did.
    let scrub: (TimelineScrub.Action) -> Void
    /// The time the lines' selection stands at, as the screen holds it whenever it is asked, which a
    /// finger on the chart moves.
    let selection: Binding<Date?>
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    // Lets from the history screen rather than @Environment, since ViewInspector builds a child view
    // outside SwiftUI and leaves an @Environment property at the simulator's value, so a view test
    // would read the callout's times in the Mac's time zone rather than the one it hosts the screen in.
    // The panels under it take them through the MomentFormatter, or as lets of their own.
    /// The locale the callout's words and numbers are written in.
    let locale: Locale
    /// The calendar the callout's times are written in.
    let calendar: Calendar
    /// The time zone the callout's times are written in.
    let timeZone: TimeZone
    /// Whether the barometer readings were taken on this device; false on one with no barometer,
    /// such as an iPad without one, whose barometer readings are synced from the person's iPhone and
    /// which the words then name as from it.
    let barometerIsOnThisDevice: Bool
    /// What the words call this device, "iPhone" or "iPad", whose barometer they name.
    let deviceName: String
    /// The features the person turned on, which offer all the weather's chart or don't.
    let optionalFeatures: Set<OptionalFeature>
    /// What the screen shows under the chart for the migraine added: the toggles for what came
    /// before it.
    @ViewBuilder let adding: Adding
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // The history screen's own gap between its parts, which the columns beside each other keep.
    @ScaledSpacing(.betweenSections) private var sectionSpacing
    // Between a group's heading and what it heads, closer than between charts, so each heading
    // reads as its group's.
    @ScaledSpacing(.betweenItems) private var headingSpacing
    @ScaledSpacing(.betweenGroups) private var groupSpacing

    /// When each entry started, or nil while they aren't known.
    private var migraineStarts: [Date]? {
        entries?.map(\.start)
    }

    var body: some View {
        switch pressure {
        case .loading:
            // The history is read in a moment; nothing to show meanwhile.
            EmptyView()
        case .loaded(let charts, let selection):
            let moments = charts.moments(migraines: migraineStarts)
            let moment = selection.moment(in: moments)
            let formatter = MomentFormatter(
                unit: charts.weatherTimeline.unit,
                entries: entries,
                locale: locale,
                calendar: calendar,
                timeZone: timeZone,
                barometerIsOnThisDevice: barometerIsOnThisDevice,
                deviceName: deviceName,
                filter: filter,
                logHoldsOtherKinds: logHoldsOtherKinds
            )
            // The lines first: where the pressure went around each migraine is what people read the
            // screen for, and the bars, which drop the time, are harder to read.
            let marks = PainMarks(
                entries: entries?.filter { charts.interval.contains($0.start) },
                isShown: showsMigraines,
                filter: filter,
                logHoldsOtherKinds: logHoldsOtherKinds
            )
            let lines = Lines(
                charts: charts,
                moments: moments,
                moment: moment,
                pulse: selection.pulse,
                marks: marks,
                firstEntry: loggedStarts?.filter { charts.interval.contains($0) }.min(),
                formatter: formatter
            )
            let offered = HistorySeries.offered(
                in: charts, barometerIsOnThisDevice: barometerIsOnThisDevice, optionalFeatures: optionalFeatures
            )
            // One stack of the charts' group and the histograms, rather than the two as siblings in
            // the screen's, so the group's zIndex ranks it over the histograms alone: on the section
            // as a whole it would land on both, which then tie, and the later would be drawn over the
            // callout and take its taps.
            VStack(alignment: .leading, spacing: sectionSpacing) {
                VStack(alignment: .leading, spacing: groupSpacing) {
                    HistorySeriesPicker(offered: offered, selection: $series)
                    chart(series.resolved(among: offered), lines, isHeld: selection.phase.isHeld)
                        .roomUnderAddedCallout(spacing: groupSpacing)
                        // Over what follows it, so a callout that grows past the chart's foot covers
                        // the buttons under it rather than showing through.
                        .zIndex(1)
                    // Under the chart whose callout added the migraine: a grid of toggles too tall to
                    // stand over the chart, the one change to the screen's layout a moment makes.
                    // At the accessibility sizes the callout of the migraine added would span the chart
                    // and run down over the toggles under it, so it stands in the column instead.
                    if dynamicTypeSize.isAccessibilitySize, !showsCallout, let added {
                        added
                    }
                    adding
                    if migraineStarts != nil, charts.hasLines {
                        VStack(alignment: .leading, spacing: headingSpacing) {
                            MigraineMarkerToggle(showsMigraines: $showsMigraines, logHoldsOtherKinds: logHoldsOtherKinds)
                            PainMarkLegend(marks: marks)
                        }
                    }
                }
                // Over the histograms' heading, so the callout covers it too.
                .zIndex(1)
                histograms(charts)
            }
        case .failed:
            Text("The pressure history can't be shown right now. Try again later.")
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .leadingReadableWidth()
        }
    }

    // Below the accessibility text sizes, where two side by side would squeeze each range's name.
    /// Whether the histograms stand side by side: in a regular width, such as a full-screen iPad's,
    /// below the accessibility text sizes.
    private var showsHistogramsBeside: Bool {
        horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize
    }

    /// What every line draws and selects with.
    private struct Lines {
        let charts: PressureCharts
        let moments: PressureMoments
        let moment: PressureMoment?
        /// The haptics the scrub has called for.
        let pulse: TimelineScrub.Pulse
        let marks: PainMarks
        /// When the earliest entry in the charts' period started, of any kind, whatever the filter
        /// shows.
        let firstEntry: Date?
        let formatter: MomentFormatter
    }

    // A line spans the forecast's time too only while it draws a forecast, so no chart runs on past
    // now into a stretch it has nothing for (PressureCharts.interval(drawing:)).
    private func timeline(_ timeline: PressureTimeline, forecast: PressureTimeline?, _ lines: Lines, callout: ChartCallout?) -> some View {
        PressureTimelinePanel(
            timeline: timeline,
            forecast: forecast,
            period: lines.charts.period,
            interval: lines.charts.interval(drawing: forecast?.segments.isEmpty == false),
            marks: lines.marks,
            firstEntry: lines.firstEntry,
            selected: lines.moment,
            pulse: lines.pulse,
            formatter: lines.formatter,
            scrub: scrub,
            selection: selection,
            addMigraine: addMigraine,
            callout: callout,
            showsLegend: $showsLegend
        )
    }

    /// The chart of `series`, with the callout of the moment selected over it.
    @ViewBuilder private func chart(_ series: HistorySeries, _ lines: Lines, isHeld: Bool) -> some View {
        let callout: ChartCallout? = showsCallout
            ? lines.moment.map { self.callout($0, series: series, lines: lines, isHeld: isHeld) }.flatMap { $0.isEmpty ? nil : .moment($0) }
            : dynamicTypeSize.isAccessibilitySize ? nil : added.map(ChartCallout.added)
        switch series {
        case .allWeather:
            AllWeatherPanel(
                charts: lines.charts, health: health, marks: lines.marks, firstEntry: lines.firstEntry, selected: lines.moment, pulse: lines.pulse,
                formatter: lines.formatter, forward: $forwardSeries, showsLegend: $showsLegend, scrub: scrub, selection: selection,
                addMigraine: addMigraine, callout: callout
            )
        case .pressure: timeline(lines.charts.weatherTimeline, forecast: lines.charts.forecastTimeline, lines, callout: callout)
        case .barometer: timeline(lines.charts.barometerTimeline, forecast: nil, lines, callout: callout)
        case .temperature: condition(lines.charts.temperatureTimeline, lines, callout: callout)
        case .humidity: condition(lines.charts.humidityTimeline, lines, callout: callout)
        case .airQuality: condition(lines.charts.airQualityTimeline, lines, callout: callout)
        }
    }

    private func condition(_ timeline: ConditionTimeline, _ lines: Lines, callout: ChartCallout?) -> some View {
        let forecast = lines.charts.forecast(continuing: timeline)
        return ConditionTimelinePanel(
            timeline: timeline,
            forecast: forecast,
            period: lines.charts.period,
            interval: lines.charts.interval(drawing: forecast?.segments.isEmpty == false),
            marks: lines.marks,
            firstEntry: lines.firstEntry,
            selected: lines.moment,
            pulse: lines.pulse,
            formatter: lines.formatter,
            scrub: scrub,
            selection: selection,
            addMigraine: addMigraine,
            callout: callout,
            showsLegend: $showsLegend
        )
    }

    /// The callout of the moment selected over the chart of `series`.
    private func callout(_ moment: PressureMoment, series: HistorySeries, lines: Lines, isHeld: Bool) -> MomentCallout {
        // Never at a moment still to come, whose words name no start either: it would be now's.
        let adder = moment.isForecast ? nil : addMigraine
        return MomentCallout(
            moment: moment,
            series: series,
            sources: [.weather, .barometer],
            conditions: lines.charts.conditionTimelines.map(\.condition),
            formatter: lines.formatter,
            isHeld: isHeld,
            addMigraine: adder.map { adder in { adder.add(moment) } },
            addWords: adder?.words(at: moment) ?? "Add a migraine here",
            showsAll: $showsAllReadings
        ) {
            scrub(.clear)
        }
    }

    // Each line says when its source has nothing for the period, and an empty histogram draws
    // nothing, so with both empty the heading would stand over nothing. Closed until opened: the
    // bars drop the time, which is what the chart above is for, so they wait until asked for.
    /// The histograms under their heading, while either has a bar.
    @ViewBuilder private func histograms(_ charts: PressureCharts) -> some View {
        if !(charts.weather.buckets.isEmpty && charts.barometer.buckets.isEmpty) {
            Disclosure(isExpanded: $showsHistograms, identifier: "histograms") {
                histogramPanels(charts)
                    .padding(.top, .betweenItems)
            } label: {
                Text("Time at each pressure")
                    .font(.sectionHeading)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    // Side by side wherever there is the width, one over the other otherwise.
    private func histogramPanels(_ charts: PressureCharts) -> some View {
        let layout = showsHistogramsBeside
            ? AnyLayout(HStackLayout(alignment: .top, spacing: sectionSpacing))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: sectionSpacing))
        return layout {
            PressureHistogramPanel(
                histogram: charts.weather, period: charts.period, locale: locale,
                barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName
            )
            PressureHistogramPanel(
                histogram: charts.barometer, period: charts.period, locale: locale,
                barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName
            )
        }
    }
}

extension TimelineScrub.Phase {
    /// Whether a moment stays selected with no finger on the chart.
    fileprivate var isHeld: Bool {
        if case .held = self { true } else { false }
    }
}
