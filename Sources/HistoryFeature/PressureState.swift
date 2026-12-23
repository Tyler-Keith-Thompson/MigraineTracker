import AirQualityHistory
import BarometerService
import Foundation
import os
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

/// The charts the history screen draws of one period's readings: a histogram and a line over time
/// for each source, a line over time of the weather's temperature, of its humidity and of the air
/// quality index, and, once read, the forecast's line of each where the weather's stops.
struct PressureCharts: Equatable {
    /// The period the readings were taken in.
    let period: HistoryPeriod
    /// The span of time the period covered when it was read.
    let interval: DateInterval
    /// The span the lines are drawn over: the period's, and the forecast's span past it while a
    /// forecast shows.
    let shownInterval: DateInterval
    /// Where the period's newest weather reading was taken, where its forecast is read, or `nil`
    /// when it has no place or there is none.
    let place: BarometerService::Coordinate?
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
    /// The weather source's forecast of the sea-level pressure from where the weather's line stops;
    /// empty until it is read, and for a period that shows none.
    let forecastTimeline: PressureTimeline
    /// The forecast's temperature from where the weather's temperature line stops; empty until it is
    /// read, and for a period that shows none.
    let forecastTemperatureTimeline: ConditionTimeline
    /// The forecast's relative humidity from where the weather's humidity line stops; empty until it
    /// is read, and for a period that shows none.
    let forecastHumidityTimeline: ConditionTimeline
    /// The air quality forecast's US Air Quality Index from where the air quality line stops; empty
    /// until it is read, for a period that shows none, and when the air quality forecast can't be
    /// read.
    let forecastAirQualityTimeline: ConditionTimeline

    /// Whether any line has a point to draw.
    var hasLines: Bool {
        !(weatherTimeline.segments.isEmpty && barometerTimeline.segments.isEmpty
            && conditionTimelines.allSatisfy(\.segments.isEmpty))
    }

    /// The lines of the weather's conditions and the air, in the order the screen draws them.
    var conditionTimelines: [ConditionTimeline] {
        [temperatureTimeline, humidityTimeline, airQualityTimeline]
    }

    /// The forecast's lines of the weather's conditions and the air, in the order of
    /// ``conditionTimelines``.
    var forecastConditionTimelines: [ConditionTimeline] {
        [forecastTemperatureTimeline, forecastHumidityTimeline, forecastAirQualityTimeline]
    }

    /// The forecast's line that goes on where `timeline`, one of ``conditionTimelines``, stops.
    func forecast(continuing timeline: ConditionTimeline) -> ConditionTimeline? {
        forecastConditionTimelines.first { $0.condition == timeline.condition }
    }

    // The migraines are passed in rather than kept, since the list can lose one to a deletion while
    // the charts stay.
    /// The moments a person can select on every line, holding those of `migraines` in the period.
    ///
    /// - Parameter migraines: When each migraine the person logged started, or nil while they
    ///   aren't known.
    /// - Returns: The moments of the weather's line, the barometer's and the forecast's, in that
    ///   order, with the temperature's, the humidity's and the air quality index's, in that order,
    ///   then their forecasts' in the same order.
    func moments(migraines: [Date]?) -> PressureMoments {
        PressureMoments(
            timelines: [weatherTimeline, barometerTimeline, forecastTimeline],
            conditions: conditionTimelines + forecastConditionTimelines,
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
        let temperature = ConditionTimeline(entries: entries, condition: .temperature(temperatureUnit))
        let humidity = ConditionTimeline(entries: entries, condition: .relativeHumidity)
        let airQuality = ConditionTimeline(entries: entries, condition: .usAirQualityIndex)
        // Empty lines of the forecast's source until it is read, so a moment's forecast values are
        // there to look up, and hold none.
        func noForecast(continuing weather: ConditionTimeline) -> ConditionTimeline {
            ConditionTimeline(forecast: [PressureReading](), continuing: weather, after: interval.end, through: interval.end)
        }
        return PressureCharts(
            period: period,
            interval: interval,
            shownInterval: interval,
            place: entries.newestWeatherPlace,
            weather: PressureHistogram(readings: readings, source: .weather, unit: unit),
            barometer: PressureHistogram(readings: readings, source: .barometer, unit: unit),
            weatherTimeline: PressureTimeline(entries: entries, source: .weather, unit: unit),
            barometerTimeline: PressureTimeline(entries: entries, source: .barometer, unit: unit),
            temperatureTimeline: temperature,
            humidityTimeline: humidity,
            airQualityTimeline: airQuality,
            forecastTimeline: PressureTimeline(entries: [], source: .forecast, unit: unit),
            forecastTemperatureTimeline: noForecast(continuing: temperature),
            forecastHumidityTimeline: noForecast(continuing: humidity),
            forecastAirQualityTimeline: noForecast(continuing: airQuality)
        )
    }

    // The lines reach to the forecast's span whether or not its last hours came, so the axis says
    // how far the period looks ahead; a forecast with no hour there draws nothing, and the axis
    // stays at now.
    // From the period's end, which is the time the charts were read at: a weather line that stopped
    // hours before it leaves those hours empty rather than to the forecast, so each is still a past
    // moment a migraine can be added at.
    // Each condition's forecast starts after the hour holding now, as the pressure's does, so one
    // whose weather line stops earlier (the air quality's, say) shows those hours as a gap.
    /// These charts with the forecast's `readings` drawn where each weather line stops, the air
    /// quality index's from the air `airQuality` gives each hour of them, from the hour after the
    /// period's end (now, as they were read) at the earliest, to the period's
    /// ``HistoryPeriod/forecastSpan`` past its end, or these charts as they are when the period
    /// shows no forecast or none of the readings falls in that span.
    func showing(forecast readings: [PressureReading], airQuality: [AirQualityReading]) -> PressureCharts {
        guard let span = period.forecastSpan else { return self }
        let end = interval.end.addingTimeInterval(span)
        let readings = readings.carrying(airQuality: airQuality)
        let forecast = PressureTimeline(
            forecast: readings,
            continuing: weatherTimeline,
            after: interval.end,
            through: end,
            unit: weatherTimeline.unit
        )
        func line(continuing weather: ConditionTimeline) -> ConditionTimeline {
            ConditionTimeline(forecast: readings, continuing: weather, after: interval.end, through: end)
        }
        let temperature = line(continuing: temperatureTimeline)
        let humidity = line(continuing: humidityTimeline)
        let airQuality = line(continuing: airQualityTimeline)
        let drawsNothing = forecast.segments.isEmpty && [temperature, humidity, airQuality].allSatisfy(\.segments.isEmpty)
        guard !drawsNothing else { return self }
        return PressureCharts(
            period: period,
            interval: interval,
            shownInterval: DateInterval(start: interval.start, end: end),
            place: place,
            weather: weather,
            barometer: barometer,
            weatherTimeline: weatherTimeline,
            barometerTimeline: barometerTimeline,
            temperatureTimeline: temperatureTimeline,
            humidityTimeline: humidityTimeline,
            airQualityTimeline: airQualityTimeline,
            forecastTimeline: forecast,
            forecastTemperatureTimeline: temperature,
            forecastHumidityTimeline: humidity,
            forecastAirQualityTimeline: airQuality
        )
    }
}

extension [PressureHistoryEntry] {
    // At the newest weather reading's place, which the fill read it at, so the dashed line goes on
    // from the solid one's place rather than from wherever the device last was.
    /// Where the newest weather reading among these was taken, or `nil` when it has no place or there
    /// is none.
    fileprivate var newestWeatherPlace: BarometerService::Coordinate? {
        compactMap { entry -> PressureReading? in
            guard case .reading(let reading) = entry, reading.source == .weather else { return nil }
            return reading
        }
        .max { $0.timestamp < $1.timestamp }?
        .location
    }
}
