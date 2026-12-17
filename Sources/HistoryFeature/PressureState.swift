import Foundation
import PressureHistogramModule
import PressureHistory
import PressureTimelineModule
import PressureUnits

extension HistoryView {
    /// What the pressure charts show: a case for each state they can be in.
    enum PressureState: Equatable {
        /// Nothing yet, while the history is read.
        case loading
        /// The charts of a period's readings.
        case loaded(PressureCharts)
        /// The history couldn't be read.
        case failed
    }
}

/// The charts the history screen draws of one period's readings: a histogram and a line over time
/// for each source.
struct PressureCharts: Equatable {
    /// The period the readings were taken in.
    let period: HistoryPeriod
    /// The span of time the period covered when it was read.
    let interval: DateInterval
    /// The weather source's sea-level pressure, counted by the hour.
    let weather: PressureHistogram
    /// The phone barometer's pressure, counted by the minute.
    let barometer: PressureHistogram
    /// The weather source's sea-level pressure over time.
    let weatherTimeline: PressureTimeline
    /// The phone barometer's pressure over time.
    let barometerTimeline: PressureTimeline

    // Off the main actor: a month of the barometer's readings, one a minute while the app was open,
    // is too many to count between frames.
    /// The charts of `entries`, read for `period` over `interval`, in `unit`.
    @concurrent
    static func charting(
        _ entries: [PressureHistoryEntry],
        over period: HistoryPeriod,
        in interval: DateInterval,
        unit: PressureUnit
    ) async -> PressureCharts {
        let readings = entries.flatMap(\.countedReadings)
        return PressureCharts(
            period: period,
            interval: interval,
            weather: PressureHistogram(readings: readings, source: .weather, unit: unit),
            barometer: PressureHistogram(readings: readings, source: .barometer, unit: unit),
            weatherTimeline: PressureTimeline(entries: entries, source: .weather, unit: unit),
            barometerTimeline: PressureTimeline(entries: entries, source: .barometer, unit: unit)
        )
    }
}
