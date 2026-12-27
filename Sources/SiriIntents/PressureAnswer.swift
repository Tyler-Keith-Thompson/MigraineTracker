import Afluent
import BarometerService
import Clocks
import DependencyInjection
import Foundation
import IntentSupport
import MigraineLog
import os
import PressureHistory
import PressureTrend
import PressureUnits
import WeatherHistory

/// Siri's answer about the air pressure.
///
/// It works while the device is locked, once it has been unlocked after it started. Before that first
/// unlock the history can't be read, and the answer says so.
struct PressureAnswer: Sendable {
    // Never sent off the device (AGENTS.md, Logging).
    private static let onDeviceLogger = Logger(subsystem: "SiriIntents", category: "OnDevice")

    /// How long the forecast is waited for before the answer goes without it.
    static let forecastLimit = Duration.seconds(3)
    /// The oldest a reading may be and still be told: a day.
    static let oldestAge: TimeInterval = 24 * 60 * 60
    // A day of readings, and the three hours and the tolerance the trend looks back from the oldest.
    /// How far back the history is read.
    static let span = oldestAge + 4 * 60 * 60

    @ConstructorInjected(Container.pressureHistoryStore) private var history: PressureHistoryStore
    @ConstructorInjected(Container.currentHourWeather) private var currentHour: CurrentHourWeather
    @ConstructorInjected(Container.weatherForecastService) private var forecastService: WeatherForecastService
    @ConstructorInjected(Container.pressureUnitPreference) private var unit: PressureUnitPreference
    @ConstructorInjected(Container.migraineLogClock) private var wallClock: WallClock
    @ConstructorInjected(Container.siriIntentsClock) private var clock: AnyClock<Duration>

    /// What Siri says: the pressure, its trend and the forecast's day ahead, or why it can't tell.
    ///
    /// When the history holds no weather of the current hour, it is filled first, for at most
    /// ``CurrentHourWeather/fillLimit``.
    ///
    /// - Parameters:
    ///   - locale: The language and region the numbers and the time are written for.
    ///   - calendar: The calendar and time zone the forecast's day and time are told in.
    /// - Throws: `CancellationError` when the task is cancelled.
    func sentence(locale: Locale, calendar: Calendar) async throws -> String {
        do {
            let now = wallClock.now
            var readings = try await readings(until: now)
            var needsLocation = false
            if !CurrentHourWeather.isHeld(in: readings, now: now) {
                needsLocation = try await currentHour.fill(until: now) == .noLocation
                readings = try await self.readings(until: now)
            }
            let words = PressureWords(unit: unit.unit, locale: locale, calendar: calendar)
            guard let latest = Self.newest(.weather, in: readings, now: now) else {
                let barometer = Self.newest(.barometer, in: readings, now: now)
                return words.sentence(barometer: barometer, needsLocation: needsLocation, now: now)
            }
            let tendency = PressureTendency(readings: readings.filter { $0.source == .weather }, at: latest.timestamp)
            let outlook = WeatherAge.isStale(latest.timestamp, now: now) ? nil : try await outlook(from: latest, now: now)
            return words.sentence(latest, tendency: tendency, outlook: outlook, now: now)
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries no reading.
            Self.onDeviceLogger.notice("PressureAnswer: the history couldn't be read: \(String(describing: error), privacy: .public)")
            return PressureWords.unreadable
        }
    }

    private func readings(until now: Date) async throws -> [PressureReading] {
        try await history.readings(in: DateInterval(start: now.addingTimeInterval(-Self.span), end: now)).execute()
            .removingSuperseded()
    }

    /// The newest of `source`'s readings no more than ``oldestAge`` before `now`.
    private static func newest(_ source: PressureSource, in readings: [PressureReading], now: Date) -> PressureReading? {
        readings.filter { $0.source == source && $0.timestamp >= now.addingTimeInterval(-oldestAge) }
            .max { $0.timestamp < $1.timestamp }
    }

    // At the reading's own place, as the change is measured from it; as Home reads it (HomeForecast),
    // written again rather than shared, a few lines over the same service. Built for this call alone, so
    // the limit cancels no one else's.
    /// The forecast's day ahead from `latest`, or `nil` when it has no place, or the forecast doesn't
    /// come within ``forecastLimit`` or doesn't say.
    private func outlook(from latest: PressureReading, now: Date) async throws -> PressureOutlook? {
        guard let place = latest.location else { return nil }
        do {
            let forecast = try await forecastService.hourlyForecast(at: place, from: latest.timestamp)
                .timeout(Self.forecastLimit, clock: clock)
                .execute()
            return PressureOutlook(from: latest, now: now, forecast: forecast.readings)
        } catch {
            try Task.checkCancellation()
            Self.onDeviceLogger.info("PressureAnswer: answering without the forecast: \(String(describing: error), privacy: .private)")
            return nil
        }
    }
}

extension Container {
    // Unique: it holds nothing of its own; the stores it uses are cached.
    /// Siri's answer about the air pressure.
    static let pressureAnswer = Factory { PressureAnswer() }
}
