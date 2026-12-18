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
        // The selection rides with the charts it was made on, so new charts, of another period,
        // come with none, and a selection can't outlive the charts it points into.
        /// The charts of a period's readings, and the moment selected on their lines.
        case loaded(PressureCharts, TimelineScrub)
        /// The history couldn't be read.
        case failed
    }
}

/// The charts the history screen draws of one period's readings: a histogram and a line over time
/// for each source, and a line over time of the weather's temperature and of its humidity.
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
    /// The weather source's temperature over time.
    let temperatureTimeline: ConditionTimeline
    /// The weather source's relative humidity over time.
    let humidityTimeline: ConditionTimeline
    /// The air quality source's US Air Quality Index over time.
    let airQualityTimeline: ConditionTimeline

    /// Whether any line has a point to draw.
    var hasLines: Bool {
        !(weatherTimeline.segments.isEmpty && barometerTimeline.segments.isEmpty
            && conditionTimelines.allSatisfy(\.segments.isEmpty))
    }

    /// The lines of the weather's conditions and the air, in the order the screen draws them.
    var conditionTimelines: [ConditionTimeline] {
        [temperatureTimeline, humidityTimeline, airQualityTimeline]
    }

    // The migraines are passed in rather than kept, since the list can lose one to a deletion while
    // the charts stay.
    /// The moments a person can select on every line, holding those of `migraines` in the period.
    ///
    /// - Parameter migraines: When each migraine the person logged started, or nil while they
    ///   aren't known.
    /// - Returns: The moments of the weather's line and the barometer's, in that order, with the
    ///   temperature's, the humidity's and the air quality index's, in that order.
    func moments(migraines: [Date]?) -> PressureMoments {
        PressureMoments(
            timelines: [weatherTimeline, barometerTimeline],
            conditions: conditionTimelines,
            migraines: migraines?.filter(interval.contains) ?? []
        )
    }

    // Off the main actor: a month of the barometer's readings, one a minute while the app was open,
    // is too many to count between frames.
    /// The charts of `entries`, read for `period` over `interval`, with pressures in `unit` and
    /// temperatures in `temperatureUnit`.
    @concurrent
    static func charting(
        _ entries: [PressureHistoryEntry],
        over period: HistoryPeriod,
        in interval: DateInterval,
        unit: PressureUnit,
        temperatureUnit: TemperatureUnit
    ) async -> PressureCharts {
        let readings = entries.flatMap(\.countedReadings)
        return PressureCharts(
            period: period,
            interval: interval,
            weather: PressureHistogram(readings: readings, source: .weather, unit: unit),
            barometer: PressureHistogram(readings: readings, source: .barometer, unit: unit),
            weatherTimeline: PressureTimeline(entries: entries, source: .weather, unit: unit),
            barometerTimeline: PressureTimeline(entries: entries, source: .barometer, unit: unit),
            temperatureTimeline: ConditionTimeline(entries: entries, condition: .temperature(temperatureUnit)),
            humidityTimeline: ConditionTimeline(entries: entries, condition: .relativeHumidity),
            airQualityTimeline: ConditionTimeline(entries: entries, condition: .usAirQualityIndex)
        )
    }
}
