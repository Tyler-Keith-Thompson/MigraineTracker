import DesignSystem
import Foundation
import SwiftUI

/// The history screen's pressure charts: for each source, its histogram and, under it, its pressure
/// over time with the migraines of the period marked, behind a button that hides the marks or shows
/// them again; or a sentence when the history can't be read.
///
/// The button shows only while a line has a point to draw and the migraines are known.
struct PressureChartsSection: View {
    /// What the charts show.
    let pressure: HistoryView.PressureState
    /// When each migraine the person logged started, in any order, or nil while they aren't known
    /// (the log is being read, or couldn't be); those in the charts' period are marked.
    let migraineStarts: [Date]?
    /// Whether the line charts mark the migraines.
    @Binding var showsMigraines: Bool

    var body: some View {
        switch pressure {
        case .loading:
            // The history is read in a moment; nothing to show meanwhile.
            EmptyView()
        case .loaded(let charts):
            if migraineStarts != nil, !(charts.weatherTimeline.segments.isEmpty && charts.barometerTimeline.segments.isEmpty) {
                MigraineMarkerToggle(showsMigraines: $showsMigraines)
            }
            PressureHistogramPanel(histogram: charts.weather, period: charts.period)
            PressureTimelinePanel(
                timeline: charts.weatherTimeline,
                period: charts.period,
                interval: charts.interval,
                migraines: migraineStarts?.filter(charts.interval.contains),
                showsMigraines: showsMigraines
            )
            PressureHistogramPanel(histogram: charts.barometer, period: charts.period)
            PressureTimelinePanel(
                timeline: charts.barometerTimeline,
                period: charts.period,
                interval: charts.interval,
                migraines: migraineStarts?.filter(charts.interval.contains),
                showsMigraines: showsMigraines
            )
        case .failed:
            Text("The pressure history can't be shown right now. Try again later.")
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
