import AirQualityHistory
import AllWeatherChart
import BarometerService
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Observation
import os
import PressureHistory
import PressureTimelineModule
import PressureUnits
import WeatherHistory

// Held by HomeModel, so the chart shows at once on a return to the tab, whole, and the day is read again
// only when something moved. The weather's forecast isn't here: the screen reads it anyway, for the day
// ahead, and HomeModel keeps it.
/// What the home screen's chart of all the weather is drawn from: the last day's readings and entries,
/// the air quality's forecast and the person's sleep and heart rate variability, the moment selected and the series brought
/// forward.
@MainActor
@Observable
final class HomeWeatherModel {
    // The one category RemoteLogging never sends: a line here says the person tries the chart, a pick that
    // stays on the device. No stage is timed either, as a span would say so too.
    nonisolated private static let onDeviceLogger = Logger(subsystem: "HomeFeature", category: "OnDevice")

    /// The last day as it was read, or `nil` before the first read or when it couldn't be.
    private(set) var day: Day?
    /// Whether a read ended with nothing to draw: the history couldn't be read, or its last day holds no
    /// weather.
    private(set) var hasNoDay = false
    /// The person's sleep and heart rate variability over the day, or `nil` without either.
    private(set) var health: HistoryHealth?
    /// The air quality's forecast, or `nil` without one.
    private(set) var air: Air?
    /// The moment selected on the chart.
    private(set) var scrub = TimelineScrub()
    // Home's alone rather than shared with History, where a pick made for a month's chart would fade this
    // one with no tap here.
    /// The series brought forward on the chart, or empty while all are at full strength.
    var forward: Set<OverlaidSeries> = []
    // Not observed: read only to decide whether to read the day again.
    @ObservationIgnored private var dayRead: DayRead?
    // Not observed: what they hold follows from what is.
    /// The day with its forecasts, kept while a finger moves the moment.
    @ObservationIgnored let shown = Remembered<HomeWeatherDay.Inputs, HomeWeatherDay>()
    /// What the chart draws, kept while a finger moves the moment.
    @ObservationIgnored let drawings = Remembered<AllWeatherDrawing.Inputs, AllWeatherDrawing>()

    /// How long the day read is shown for before a return to the screen reads it again, though nothing
    /// was written since: its end is the chart's now.
    static let dayAge: TimeInterval = 15 * 60

    /// Nothing read yet.
    nonisolated init() { }

    /// Reads the day up to now, then the air quality's forecast and the Health data beside each other,
    /// showing each as it comes; one that fails leaves only its own series out.
    ///
    /// - Parameters:
    ///   - latest: The newest weather reading the screen shows, at whose place the air is read.
    ///   - services: What each is read through.
    ///   - calendar: The person's calendar.
    ///   - timeZone: Their time zone.
    func read(for latest: PressureReading, through services: HomeWeatherServices, calendar: Calendar, timeZone: TimeZone) async {
        await readDay(for: latest, through: services, calendar: calendar)
        guard !Task.isCancelled, let day else { return }
        let request = HistoryHealth.Request(charts: day.charts, starts: [], calendar: calendar, timeZone: timeZone)
        async let airRead: Void = readAir(for: latest, through: services)
        async let healthRead: Void = readHealth(request, through: services)
        _ = await (airRead, healthRead)
    }

    /// Moves the moment selected by `action` over `moments`, those the chart shows.
    func scrub(_ action: TimelineScrub.Action, over moments: PressureMoments) {
        scrub = scrub.applying(action, over: moments)
    }

    private func readDay(for latest: PressureReading, through services: HomeWeatherServices, calendar: Calendar) async {
        let now = services.clock.now
        // Taken before the reads, so a change while they run reads again.
        let read = DayRead(
            latest: latest,
            history: services.history.revision,
            log: services.log.revision,
            unit: services.unit.unit,
            temperatureUnit: services.temperatureUnit.unit,
            calendar: calendar
        )
        if let day, dayRead == read, abs(now.timeIntervalSince(day.charts.interval.end)) < Self.dayAge { return }
        let interval = HistoryPeriod.day.interval(endingAt: now, in: calendar)
        async let entries = Self.entries(in: interval, of: services.log)
        let readings = await Self.readings(in: interval, of: services.history)
        guard let readings else {
            guard !Task.isCancelled else { return }
            (day, hasNoDay) = (nil, true)
            return
        }
        let charts = await PressureCharts.charting(
            readings, over: .day, in: interval, unit: read.unit, temperatureUnit: read.temperatureUnit
        )
        let started = await entries
        guard !Task.isCancelled else { return }
        dayRead = read
        hasNoDay = !charts.hasLines
        day = charts.hasLines
            ? Day(charts: charts, entries: started, barometerIsOnThisDevice: services.barometer.isAvailable)
            : nil
    }

    private func readAir(for latest: PressureReading, through services: HomeWeatherServices) async {
        guard air?.latest != latest else { return }
        let hours = await HistoryForecast.airQuality(
            at: latest.location,
            from: services.clock.now,
            service: services.airForecast,
            clock: services.homeClock,
            stage: nil
        )
        guard !Task.isCancelled else { return }
        air = hours.isEmpty ? nil : Air(latest: latest, hours: hours)
    }

    // Each time the screen appears, as nothing says when Health changed or whether the person still shares it.
    private func readHealth(_ request: HistoryHealth.Request?, through services: HomeWeatherServices) async {
        guard let request else { return }
        let read = await HistoryHealth.reading(request, service: services.health, clock: services.homeClock)
        guard !Task.isCancelled else { return }
        health = read
    }

    /// The readings `store` holds in `interval`, or `nil` when they can't be read.
    nonisolated private static func readings(in interval: DateInterval, of store: PressureHistoryStore) async -> [PressureHistoryEntry]? {
        do {
            return try await store.entries(in: interval).execute()
        } catch is CancellationError {
            onDeviceLogger.debug("HomeWeatherModel: reading the day was cancelled")
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries nothing the phone recorded.
            onDeviceLogger.error("HomeWeatherModel: reading the day failed: \(String(describing: error), privacy: .public)")
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            onDeviceLogger.error("HomeWeatherModel: reading the day failed: \(String(describing: error), privacy: .private)")
        }
        return nil
    }

    // The day's alone, where History reads the whole log for its other periods and its list.
    /// The entries `log` holds that started in `interval`, or `nil` when they can't be read.
    nonisolated private static func entries(in interval: DateInterval, of log: MigraineLogStore) async -> [MigraineEntry]? {
        do {
            return try await log.entries(in: interval).execute()
        } catch is CancellationError {
            onDeviceLogger.debug("HomeWeatherModel: reading the day's entries was cancelled")
        } catch let error as MigraineLogError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            onDeviceLogger.error("HomeWeatherModel: reading the day's entries failed: \(String(describing: error), privacy: .public)")
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            onDeviceLogger.error("HomeWeatherModel: reading the day's entries failed: \(String(describing: error), privacy: .private)")
        }
        return nil
    }
}

extension HomeWeatherModel {
    /// The last day as it was read.
    struct Day: Equatable {
        /// Its lines, before any forecast.
        let charts: PressureCharts
        /// The entries that started in it, or `nil` when the log couldn't be read.
        let entries: [MigraineEntry]?
        /// Whether its barometer readings were taken on this device.
        let barometerIsOnThisDevice: Bool
    }

    /// The air quality's forecast, and what it was read for.
    struct Air: Equatable {
        /// The weather reading at whose place it was read.
        let latest: PressureReading
        /// Its hours.
        let hours: [AirQualityReading]
    }

    /// What a day read depends on: a change of any of it reads it again.
    private struct DayRead: Equatable {
        let latest: PressureReading
        let history: Int
        let log: Int
        let unit: PressureUnit
        let temperatureUnit: TemperatureUnit
        let calendar: Calendar
    }
}

extension HomeModel {
    /// The last day with what is forecast after it, as the chart of all the weather draws it, or `nil`
    /// before it is read.
    var allWeather: HomeWeatherDay? {
        guard let day = weather.day else { return nil }
        // Read at the place the day's line ends at, or it would go on from another place's weather.
        let forecast: [PressureReading] = if case .read(let forecast, let place) = forecast, place == day.charts.place {
            forecast.readings
        } else {
            []
        }
        let air = weather.air.flatMap { $0.latest.location == day.charts.place ? $0.hours : nil } ?? []
        return weather.shown.output(of: HomeWeatherDay.Inputs(day: day, forecast: forecast, air: air), HomeWeatherDay.init)
    }
}

/// The last day with what is forecast after it, and the moments a person can select on it.
struct HomeWeatherDay {
    /// The day as it was read.
    let day: HomeWeatherModel.Day
    /// Its lines with their forecasts.
    let charts: PressureCharts
    /// The moments on them.
    let moments: PressureMoments

    /// What it is worked out from.
    struct Inputs: Equatable {
        let day: HomeWeatherModel.Day
        let forecast: [PressureReading]
        let air: [AirQualityReading]
    }

    init(_ inputs: Inputs) {
        day = inputs.day
        charts = inputs.day.charts.showing(forecast: inputs.forecast, airQuality: inputs.air)
        moments = charts.moments(migraines: inputs.day.entries?.map(\.start))
    }
}
