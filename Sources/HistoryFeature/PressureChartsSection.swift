import DesignSystem
import Foundation
import MigraineLog
import PressureTimelineModule
import SwiftUI

/// The history screen's charts: each source's pressure over time, the weather's then the
/// barometer's, then the weather's temperature, its humidity and the US Air Quality Index over
/// time, with the entries of the period the filter shows marked, behind a button that hides the
/// marks or shows them again, and the key to the marks under the lines once they mark a kind other
/// than a migraine; then, under a heading of their own, each source's histogram in the same order;
/// or a sentence when the history can't be read.
///
/// A source with no readings in the period says so in place of its line and has no histogram, and
/// a condition with no value says so in place of its line; the heading shows only while a histogram
/// does. The button shows only while a line has a point to draw and the migraines are known.
///
/// Between the two pressure lines, while any line has a point, the readout of the moment selected
/// on them: every line selects the same moment, so dragging along any moves the mark on all. Its
/// button, and a VoiceOver action on each line, add a migraine at the moment; what the screen shows
/// for adding it follows the readout.
///
/// In a regular width, such as a full-screen iPad's, below the accessibility text sizes, the lines
/// take the width but for a column beside them, where the readout stands with what follows it, and
/// the two histograms stand side by side.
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
    @ScaledMetric(relativeTo: .largeTitle) private var sectionSpacing: CGFloat = 24
    // Wide enough for the readout's longest line at the default text size, growing with the text.
    @ScaledMetric(relativeTo: .title2) private var readoutWidth: CGFloat = 340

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
                marks: marks,
                firstEntry: loggedStarts?.filter { charts.interval.contains($0) }.min(),
                formatter: formatter
            )
            if migraineStarts != nil, charts.hasLines {
                MigraineMarkerToggle(showsMigraines: $showsMigraines, logHoldsOtherKinds: logHoldsOtherKinds)
            }
            // One container whose layout follows the width, rather than a stack for each, so the
            // lines, the readout and the panel for adding a migraine keep their identity, and their
            // state, when the size class changes; the panel would otherwise appear again and take
            // VoiceOver's focus.
            // Beside: the lines take the screen's width, and the readout stands next to every one
            // of them at once. Between: above the barometer's line, which a hand dragging along it
            // doesn't cover.
            SideColumnLayout(sideColumnWidth: showsReadoutBeside ? readoutWidth : nil, spacing: sectionSpacing) {
                timeline(charts.weatherTimeline, forecast: charts.forecastTimeline, lines)
                Group {
                    readout(lines, selection: selection)
                    // Under the readout whose button opened it, where the person's eyes are, and
                    // apart from it, so it stays when the moment is cleared or another is picked.
                    adding
                }
                .inSideColumn()
                timeline(charts.barometerTimeline, forecast: nil, lines)
                // Under the pressure's lines, which are what the screen is for; the same width of
                // time and the same marks, so a migraine's mark reads across all five.
                conditions(lines)
                // Under all five lines, which share it, and over the histograms, which mark nothing.
                PainMarkLegend(marks: marks)
            }
            histograms(charts)
        case .failed:
            Text("The pressure history can't be shown right now. Try again later.")
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // Below the accessibility text sizes: there, a readout beside the lines would squeeze both to a
    // few words a line, so it stands between them as on an iPhone. Split View and Slide Over are
    // compact, and do the same.
    /// Whether the readout stands beside the lines rather than between them: in a regular width,
    /// such as a full-screen iPad's, below the accessibility text sizes.
    private var showsReadoutBeside: Bool {
        horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize
    }

    /// What every line draws and selects with.
    private struct Lines {
        let charts: PressureCharts
        let moments: PressureMoments
        let moment: PressureMoment?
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
            formatter: lines.formatter,
            scrub: scrub,
            addMigraine: addMigraine
        )
    }

    private func conditions(_ lines: Lines) -> some View {
        ForEach(lines.charts.conditionTimelines, id: \.condition) { timeline in
            ConditionTimelinePanel(
                timeline: timeline,
                period: lines.charts.period,
                interval: lines.charts.shownInterval,
                marks: lines.marks,
                firstEntry: lines.firstEntry,
                selected: lines.moment,
                formatter: lines.formatter,
                scrub: scrub,
                addMigraine: addMigraine
            )
        }
    }

    /// The readout of the moment selected, while any line has a point.
    @ViewBuilder private func readout(_ lines: Lines, selection: TimelineScrub) -> some View {
        if lines.moments.span != nil {
            MomentReadout(
                moment: lines.moment,
                sources: [.weather, .barometer],
                conditions: lines.charts.conditionTimelines.map(\.condition),
                pulse: selection.pulse,
                formatter: lines.formatter,
                // Never at a moment still to come.
                addMigraine: lines.moment.flatMap { moment in moment.isForecast ? nil : addMigraine.map { add in { add(moment) } } }
            ) {
                scrub(.clear)
            }
        }
    }

    // Each line says when its source has nothing for the period, and an empty histogram draws
    // nothing, so with both empty the heading would stand over nothing. Side by side wherever the
    // readout stands beside the lines, one over the other otherwise.
    /// The histograms under their heading, while either has a bar.
    @ViewBuilder private func histograms(_ charts: PressureCharts) -> some View {
        if !(charts.weather.buckets.isEmpty && charts.barometer.buckets.isEmpty) {
            Text("How often the pressure stood in each range")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            let layout = showsReadoutBeside
                ? AnyLayout(HStackLayout(alignment: .top, spacing: sectionSpacing))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: sectionSpacing))
            layout {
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
}
