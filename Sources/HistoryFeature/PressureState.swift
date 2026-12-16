import PressureHistogramModule

extension HistoryView {
    /// What the pressure charts show: a case for each state they can be in.
    enum PressureState: Equatable {
        /// Nothing yet, while the history is read.
        case loading
        /// The histograms of a period's readings.
        case loaded(PressureHistograms)
        /// The history couldn't be read.
        case failed
    }

    /// The two histograms the screen charts, of one period's readings.
    struct PressureHistograms: Equatable {
        /// The period the readings were taken in.
        let period: HistoryPeriod
        /// The weather source's sea-level pressure, counted by the hour.
        let weather: PressureHistogram
        /// The phone barometer's pressure, counted by the minute.
        let barometer: PressureHistogram
    }
}
