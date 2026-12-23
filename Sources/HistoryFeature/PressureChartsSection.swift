import DesignSystem
import Foundation
import MigraineLog
import PressureTimelineModule
import SwiftUI

/// The history screen's charts: one chart at a time, picked by chips ("Pressure", "Barometer",
/// "Temperature", "Humidity", "Air"), under a header that shows its newest value or the value at the
/// moment selected, with the entries of the period the filter shows marked, behind a button that
/// hides the marks or shows them again, and the key to the marks under the chart once they mark a
/// kind other than a migraine; then, under "Time at each pressure", closed until opened, each
/// source's histogram; or a sentence when the history can't be read.
///
/// Every chart selects the same moment, so the moment stays while another chart is picked. Once the
/// finger lifts, or VoiceOver steps to a moment, the readout of every value there stands above the
/// chips, with its button that adds a migraine at the moment; what the screen shows for adding it
/// follows the readout.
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
    /// Every entry the person logged that the filter shows, in any order, or nil while they aren't
    /// known (the log is being read, or couldn't be); those in the charts' period are marked, each
    /// by its kind, and the readout names the kind of each in the moment selected.
    let entries: [MigraineEntry]?
    /// When every entry in the log started, whatever the filter shows, or nil while they aren't
    /// known; the whole history's lines reach back to the earliest, so they span the same time
    /// whichever kind is picked.
    let loggedStarts: [Date]?
    /// Which kinds the filter shows, which the marks' and the readout's words follow.
    let filter: PainKindFilter
    /// Whether the log holds a kind other than a migraine, in or out of the period.
    let logHoldsOtherKinds: Bool
    /// Whether the line charts mark the migraines.
    @Binding var showsMigraines: Bool
    /// The chart the person picked, kept across periods.
    @Binding var series: HistorySeries
    /// Whether the histograms show, under their heading.
    @Binding var showsHistograms: Bool
    /// Moves the selection on the lines by what the person did.
    let scrub: (TimelineScrub.Action) -> Void
    /// Asks when a migraine added at a moment started, or nil while none can be added.
    let addMigraine: ((PressureMoment) -> Void)?
    // Lets from the history screen rather than @Environment, since ViewInspector builds a child view
    // outside SwiftUI and leaves an @Environment property at the simulator's value, so a view test
    // would read the readout's times in the Mac's time zone rather than the one it hosts the screen in.
    // The panels under it take them through the MomentFormatter, or as lets of their own.
    /// The locale the readout's words and numbers are written in.
    let locale: Locale
    /// The calendar the readout's times are written in.
    let calendar: Calendar
    /// The time zone the readout's times are written in.
    let timeZone: TimeZone
    /// Whether the barometer readings were taken on this device; false on one with no barometer,
    /// such as an iPad without one, whose barometer readings are synced from the person's iPhone and
    /// which the words then name as from it.
    let barometerIsOnThisDevice: Bool
    /// What the words call this device, "iPhone" or "iPad", whose barometer they name.
    let deviceName: String
    /// What the screen shows for adding a migraine: the question of when it started, and what it
    /// says about the one added, with Undo.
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
            let offered = HistorySeries.offered(in: charts, barometerIsOnThisDevice: barometerIsOnThisDevice)
            // Only once the finger lifts, or VoiceOver steps: while it drags, the header over the
            // chart shows the moment, and a card opening above would move the chart under it.
            if case .held = selection.phase, let moment {
                readout(moment, lines: lines)
                    .leadingReadableWidth()
            }
            // Under the readout whose button opened it, where the person's eyes are, and apart from
            // it, so it stays when the moment is cleared or another is picked.
            adding
                .leadingReadableWidth()
            VStack(alignment: .leading, spacing: groupSpacing) {
                HistorySeriesPicker(offered: offered, selection: $series)
                chart(series.resolved(among: offered), lines)
                if migraineStarts != nil, charts.hasLines {
                    VStack(alignment: .leading, spacing: headingSpacing) {
                        MigraineMarkerToggle(showsMigraines: $showsMigraines, logHoldsOtherKinds: logHoldsOtherKinds)
                        PainMarkLegend(marks: marks)
                    }
                    .leadingReadableWidth()
                }
            }
            histograms(charts)
        case .failed:
            Text("The pressure history can't be shown right now. Try again later.")
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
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

    // Every line spans the forecast's time too while one shows, so each lines up with the others.
    private func timeline(_ timeline: PressureTimeline, forecast: PressureTimeline?, _ lines: Lines) -> some View {
        PressureTimelinePanel(
            timeline: timeline,
            forecast: forecast,
            period: lines.charts.period,
            interval: lines.charts.shownInterval,
            marks: lines.marks,
            firstEntry: lines.firstEntry,
            selected: lines.moment,
            pulse: lines.pulse,
            formatter: lines.formatter,
            scrub: scrub,
            addMigraine: addMigraine
        )
    }

    /// The chart of `series`.
    @ViewBuilder private func chart(_ series: HistorySeries, _ lines: Lines) -> some View {
        switch series {
        case .pressure: timeline(lines.charts.weatherTimeline, forecast: lines.charts.forecastTimeline, lines)
        case .barometer: timeline(lines.charts.barometerTimeline, forecast: nil, lines)
        case .temperature: condition(lines.charts.temperatureTimeline, lines)
        case .humidity: condition(lines.charts.humidityTimeline, lines)
        case .airQuality: condition(lines.charts.airQualityTimeline, lines)
        }
    }

    private func condition(_ timeline: ConditionTimeline, _ lines: Lines) -> some View {
        ConditionTimelinePanel(
            timeline: timeline,
            period: lines.charts.period,
            interval: lines.charts.shownInterval,
            marks: lines.marks,
            firstEntry: lines.firstEntry,
            selected: lines.moment,
            pulse: lines.pulse,
            formatter: lines.formatter,
            scrub: scrub,
            addMigraine: addMigraine
        )
    }

    /// The readout of the moment held.
    private func readout(_ moment: PressureMoment, lines: Lines) -> some View {
        MomentReadout(
            moment: moment,
            sources: [.weather, .barometer],
            conditions: lines.charts.conditionTimelines.map(\.condition),
            formatter: lines.formatter,
            // Never at a moment still to come.
            addMigraine: moment.isForecast ? nil : addMigraine.map { add in { add(moment) } }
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
            DisclosureGroup(isExpanded: $showsHistograms) {
                // Only while open, so a closed group holds nothing to read or find.
                if showsHistograms {
                    histogramPanels(charts)
                        .padding(.top, .betweenItems)
                }
            } label: {
                Text("Time at each pressure")
                    .font(.sectionHeading)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
            }
            .accessibilityIdentifier("histograms")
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
