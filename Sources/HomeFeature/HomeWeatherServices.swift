import AirQualityHistory
import BarometerService
import Clocks
import DependencyInjection
import HealthService
import MigraineLog
import PressureHistory
import PressureUnits
import SwiftUI

// Apart from the screen's own, and made only for a person who tries the chart here, so without it the
// screen resolves and reads nothing more.
/// What the home screen's chart of all the weather is read through.
struct HomeWeatherServices: Sendable {
    @ConstructorInjected(Container.pressureHistoryStore) var history: PressureHistoryStore
    @ConstructorInjected(Container.migraineLogStore) var log: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) var clock: WallClock
    @ConstructorInjected(Container.barometerService) var barometer: BarometerService
    @ConstructorInjected(Container.airQualityForecastService) var airForecast: AirQualityForecastService
    @ConstructorInjected(Container.healthService) var health: HealthService
    @ConstructorInjected(Container.pressureUnitPreference) var unit: PressureUnitPreference
    @ConstructorInjected(Container.temperatureUnitPreference) var temperatureUnit: TemperatureUnitPreference
    /// The clock the reads' time runs on.
    @ConstructorInjected(Container.homeClock) var homeClock: AnyClock<Duration>
}

extension View {
    /// Reads the day the chart of all the weather draws into `model` as the screen appears, for each newer
    /// weather reading and each time the person logs or removes an entry, and lets go of the moment
    /// selected as the screen goes away.
    ///
    /// - Parameters:
    ///   - model: The model that keeps it.
    ///   - services: What it is read through, or `nil`, which reads nothing.
    ///   - latest: The newest weather reading the screen shows, or `nil` while it shows none, when nothing
    ///     is read.
    ///   - calendar: The person's calendar.
    ///   - timeZone: Their time zone.
    /// - Returns: The view, with the task that reads it.
    func readingAllWeather(
        into model: HomeModel, through services: HomeWeatherServices?, for latest: PressureReading?, calendar: Calendar, timeZone: TimeZone
    ) -> some View {
        task(id: HomeWeatherRead(latest: services == nil ? nil : latest, logChanges: services == nil ? 0 : model.risk.logChanges)) {
            guard let services, let latest else { return }
            await model.weather.read(for: latest, through: services, calendar: calendar, timeZone: timeZone)
        }
        .onDisappear {
            if services != nil, let day = model.allWeather { model.weather.scrub(.clear, over: day.moments) }
        }
    }
}

/// What starts a read of the day.
private struct HomeWeatherRead: Equatable {
    let latest: PressureReading?
    let logChanges: Int
}
