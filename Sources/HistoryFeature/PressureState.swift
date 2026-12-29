import AllWeatherChart
import Foundation
import os
import PressureHistory
import PressureTimelineModule
import PressureUnits
import SwiftUI

extension HistoryView {
    /// What the pressure charts show: a case for each state they can be in.
    enum PressureState: Equatable {
        /// Nothing yet, while the history is read.
        case loading
        // The selection rides with the charts it was made on, so new charts, of another period,
        // come with none, and a selection can't outlive the charts it points into.
        /// The charts of a period's readings, and the moment selected on their lines.
        case loaded(PressureCharts, TimelineScrub)
        /// The history couldn't be read.
        case failed
    }
}

extension HistoryView.PressureState {
    private static let logger = Logger(subsystem: "HistoryFeature", category: "PressureState")

    /// The charts of `period`'s entries in `store` over `interval` in the person's units, or
    /// ``failed`` when the history can't be read; `nil` when the read is cancelled.
    static func reading(
        _ period: HistoryPeriod,
        in interval: DateInterval,
        from store: PressureHistoryStore,
        unit: PressureUnit,
        temperatureUnit: TemperatureUnit
    ) async -> Self? {
        do {
            let entries = try await store.entries(in: interval).execute()
            let charts = await PressureCharts.charting(entries, over: period, in: interval, unit: unit, temperatureUnit: temperatureUnit)
            return .loaded(charts, TimelineScrub())
        } catch is CancellationError {
            return nil
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries nothing the phone recorded.
            logger.error("Reading the pressure history failed: \(String(describing: error), privacy: .public)")
            return .failed
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            logger.error("Reading the pressure history failed: \(String(describing: error), privacy: .private)")
            return .failed
        }
    }
}

@MainActor
extension Binding<HistoryView.PressureState> {
    // Read from the screen's state when asked rather than as its body ran, so the charts, which SwiftUI
    // leaves as they are while the selection moves, can hold it from their first drawing on.
    // The chart reports the time under the finger while it's down and nil once it lifts, which
    // keeps the moment rather than dropping it; the moment's start is what it reads back.
    /// The time the charts' selection stands at, the moment's start, or nil while there is none, which
    /// a finger on a chart moves through `scrub`.
    func selection(moving scrub: @escaping (TimelineScrub.Action) -> Void) -> Binding<Date?> {
        Binding<Date?> {
            guard case .loaded(_, let selection) = wrappedValue else { return nil }
            return selection.selected
        } set: { date in
            scrub(date.map(TimelineScrub.Action.drag) ?? .lift)
        }
    }
}

extension HistoryView.PressureState {
    /// The Health read for the charts showing, or `nil` while none are or `series` isn't all the
    /// weather's.
    func healthRequest(for series: HistorySeries, starts: [Date]?, calendar: Calendar, timeZone: TimeZone) -> HistoryHealth.Request? {
        guard case .loaded(let charts, _) = self, series == .allWeather else { return nil }
        return HistoryHealth.Request(charts: charts, starts: starts ?? [], calendar: calendar, timeZone: timeZone)
    }
}
