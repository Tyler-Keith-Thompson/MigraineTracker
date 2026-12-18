import DesignSystem
import Foundation
import MigraineLog
import PressureTimelineModule
import SwiftUI

/// The history screen's charts: each source's pressure over time, the weather's then the
/// barometer's, then the weather's temperature and its humidity over time, with the entries of
/// the period the filter shows marked, behind a button that hides the marks or shows them again,
/// and the key to the marks under the lines once they mark a kind other than a migraine; then,
/// under a heading of their own, each source's histogram in the same order; or a sentence when the
/// history can't be read.
///
/// A source with no readings in the period says so in place of its line and has no histogram, and
/// a condition with no value says so in place of its line; the heading shows only while a histogram
/// does. The button shows only while a line has a point to draw and the migraines are known.
///
/// Between the two pressure lines, while any line has a point, the readout of the moment selected
/// on them: every line selects the same moment, so dragging along any moves the mark on all. Its
/// button, and a VoiceOver action on each line, add a migraine at the moment; what the screen shows
/// for adding it follows the readout.
struct PressureChartsSection<Adding: View>: View {
    /// What the charts show.
    let pressure: HistoryView.PressureState
    /// Every entry the person logged that the filter shows, in any order, or nil while they aren't
    /// known (the log is being read, or couldn't be); those in the charts' period are marked, each
    /// by its kind, and the readout names the kind of each in the moment selected.
    let entries: [MigraineEntry]?
    /// Which kinds the filter shows, which the marks' words follow.
    let filter: PainKindFilter
    /// Whether the log holds a kind other than a migraine, in or out of the period.
    let logHoldsOtherKinds: Bool
    /// Whether the line charts mark the migraines.
    @Binding var showsMigraines: Bool
    /// Moves the selection on the lines by what the person did.
    let scrub: (TimelineScrub.Action) -> Void
    /// Asks when a migraine added at a moment started, or nil while none can be added.
    let addMigraine: ((PressureMoment) -> Void)?
    /// What the screen shows for adding a migraine: the question of when it started, and what it
    /// says about the one added, with Undo.
    @ViewBuilder let adding: Adding
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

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
                timeZone: timeZone
            )
            // The lines first: where the pressure went around each migraine is what people read the
            // screen for, and the bars, which drop the time, are harder to read.
            let marks = PainMarks(
                entries: entries?.filter { charts.interval.contains($0.start) },
                isShown: showsMigraines,
                filter: filter,
                logHoldsOtherKinds: logHoldsOtherKinds
            )
            if migraineStarts != nil, charts.hasLines {
                MigraineMarkerToggle(showsMigraines: $showsMigraines, logHoldsOtherKinds: logHoldsOtherKinds)
            }
            PressureTimelinePanel(
                timeline: charts.weatherTimeline,
                period: charts.period,
                interval: charts.interval,
                marks: marks,
                selected: moment,
                formatter: formatter,
                scrub: scrub,
                addMigraine: addMigraine
            )
            // Between the lines rather than under both, so it stands next to each: above the
            // barometer's, which a hand dragging along it doesn't cover.
            if moments.span != nil {
                MomentReadout(
                    moment: moment,
                    sources: [.weather, .barometer],
                    conditions: [charts.temperatureTimeline.condition, charts.humidityTimeline.condition],
                    pulse: selection.pulse,
                    formatter: formatter,
                    addMigraine: moment.flatMap { moment in addMigraine.map { add in { add(moment) } } }
                ) {
                    scrub(.clear)
                }
            }
            // Under the readout whose button opened it, where the person's eyes are, and apart from
            // it, so it stays when the moment is cleared or another is picked.
            adding
            PressureTimelinePanel(
                timeline: charts.barometerTimeline,
                period: charts.period,
                interval: charts.interval,
                marks: marks,
                selected: moment,
                formatter: formatter,
                scrub: scrub,
                addMigraine: addMigraine
            )
            // Under the pressure's lines, which are what the screen is for; the same width of time
            // and the same marks, so a migraine's mark reads across all four.
            ForEach([charts.temperatureTimeline, charts.humidityTimeline], id: \.condition) { timeline in
                ConditionTimelinePanel(
                    timeline: timeline,
                    period: charts.period,
                    interval: charts.interval,
                    marks: marks,
                    selected: moment,
                    formatter: formatter,
                    scrub: scrub,
                    addMigraine: addMigraine
                )
            }
            // Under all four lines, which share it, and over the histograms, which mark nothing.
            PainMarkLegend(marks: marks)
            // Each line says when its source has nothing for the period, and an empty histogram
            // draws nothing, so with both empty the heading would stand over nothing.
            if !(charts.weather.buckets.isEmpty && charts.barometer.buckets.isEmpty) {
                Text("How often the pressure stood in each range")
                    .font(.titleBold)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            PressureHistogramPanel(histogram: charts.weather, period: charts.period)
            PressureHistogramPanel(histogram: charts.barometer, period: charts.period)
        case .failed:
            Text("The pressure history can't be shown right now. Try again later.")
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
