import BarometerService
import Foundation

extension TrainingExample {
    // What follows an hour, not only what came before it: a migraine often comes on the day the
    // pressure falls rather than after the fall, so the hours ahead say more about the next day
    // than the hours behind. Fitted to what the history holds after each hour, and asked about the
    // forecast for the hour of now, the way a forecast is a guess at what the history will hold.
    // The labels can't leak through them: they are weather alone, which the forecast knows as well.
    /// How the weather source's weather goes on in the hours after an hour: what the history holds
    /// after a past hour, and what the forecast says after the hour of now.
    ///
    /// Each change is the value that many hours after the hour less the value at the hour, so it is
    /// negative when the value will fall, and `nil` when neither the history nor the forecast gives
    /// the later hour.
    public struct ForecastFeatures: Hashable, Sendable {
        /// How the sea-level pressure changes, in hectopascals, or `nil` without a pressure at the
        /// hour.
        public let pressure: ChangesAhead?
        /// The lowest pressure of the 24 hours after, or `nil` when one of them has none.
        public let pressureLow: LowAhead?
        /// How the temperature changes, in degrees Celsius, or `nil` without one at the hour.
        public let temperature: ChangesAhead?
        /// How the relative humidity changes, in percent, or `nil` without one at the hour.
        public let relativeHumidity: ChangesAhead?

        /// The features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - pressure: How the pressure changes, in hectopascals.
        ///   - pressureLow: The lowest pressure of the 24 hours after.
        ///   - temperature: How the temperature changes, in degrees Celsius.
        ///   - relativeHumidity: How the relative humidity changes, in percent.
        public init(
            pressure: ChangesAhead? = nil,
            pressureLow: LowAhead? = nil,
            temperature: ChangesAhead? = nil,
            relativeHumidity: ChangesAhead? = nil
        ) {
            self.pressure = pressure
            self.pressureLow = pressureLow
            self.temperature = temperature
            self.relativeHumidity = relativeHumidity
        }

        /// The features `pressure`, `temperature` and `humidity` give after `hour`.
        init(_ ahead: WeatherAhead, after hour: Int) {
            self.init(
                pressure: ChangesAhead(levels: ahead.pressure, after: hour),
                pressureLow: LowAhead(levels: ahead.pressure, after: hour),
                temperature: ChangesAhead(levels: ahead.temperature, after: hour),
                relativeHumidity: ChangesAhead(levels: ahead.humidity, after: hour)
            )
        }
    }

    /// How one quantity changes over the hours after an hour, in its unit: the value that many hours
    /// after less the value at the hour.
    public struct ChangesAhead: Hashable, Sendable {
        /// The change over the next 6 hours, or `nil` when it isn't known.
        public let sixHourChange: Double?
        /// The change over the next 12 hours, or `nil` when it isn't known.
        public let twelveHourChange: Double?
        /// The change over the next 24 hours, or `nil` when it isn't known.
        public let twentyFourHourChange: Double?

        /// The changes, as given.
        ///
        /// - Parameters:
        ///   - sixHourChange: The change over the next 6 hours, or `nil`.
        ///   - twelveHourChange: The change over the next 12 hours, or `nil`.
        ///   - twentyFourHourChange: The change over the next 24 hours, or `nil`.
        public init(sixHourChange: Double?, twelveHourChange: Double?, twentyFourHourChange: Double?) {
            self.sixHourChange = sixHourChange
            self.twelveHourChange = twelveHourChange
            self.twentyFourHourChange = twentyFourHourChange
        }

        /// The changes `levels` gives after `hour`, or `nil` when it has no value at `hour`.
        init?(levels: AheadLevels, after hour: Int) {
            guard let level = levels[hour] else {
                return nil
            }
            self.init(
                sixHourChange: levels[hour + 6].map { $0 - level },
                twelveHourChange: levels[hour + 12].map { $0 - level },
                twentyFourHourChange: levels[hour + 24].map { $0 - level }
            )
        }
    }

    // Every hour of the day after, or none: a low read through a gap could miss the deepest hour,
    // and the forecast gives every hour.
    /// The lowest pressure of the 24 hours after an hour, and how long after it comes.
    public struct LowAhead: Hashable, Sendable {
        /// The hours the low is looked for in, after the hour: 24.
        public static let hours = 24

        /// The lowest pressure of the hours after less the pressure at the hour, in hectopascals:
        /// negative when the pressure will fall below the hour's, positive when it only rises.
        public let change: Double
        /// How many hours after the hour the lowest pressure first comes: 1 through ``hours``.
        public let hoursToLow: Int

        /// A low of `change`, `hoursToLow` hours after the hour.
        ///
        /// - Parameters:
        ///   - change: The lowest pressure less the hour's, in hectopascals.
        ///   - hoursToLow: How many hours after the hour it first comes.
        public init(change: Double, hoursToLow: Int) {
            self.change = change
            self.hoursToLow = hoursToLow
        }

        /// The low `levels` gives after `hour`, or `nil` when it has no pressure at `hour` or at one
        /// of the ``hours`` after.
        init?(levels: AheadLevels, after hour: Int) {
            guard let level = levels[hour] else {
                return nil
            }
            var lowLevel = Double.infinity
            var hoursToLow = 0
            for offset in 1 ... Self.hours {
                guard let later = levels[hour + offset] else {
                    return nil
                }
                if later < lowLevel {
                    lowLevel = later
                    hoursToLow = offset
                }
            }
            self.init(change: lowLevel - level, hoursToLow: hoursToLow)
        }
    }
}

// The history over the forecast: an hour the history holds happened, and the forecast was only a
// guess at it.
/// One quantity's value at each whole hour, from the history where it has one and from the
/// forecast where it doesn't.
struct AheadLevels {
    /// The levels the history gives.
    let history: HourlyLevels
    /// The levels the forecast gives.
    let forecast: HourlyLevels

    /// The value at `hour`, or `nil` when neither gives one.
    subscript(hour: Int) -> Double? {
        history[hour] ?? forecast[hour]
    }
}

/// The levels what follows an hour is read from: the weather's pressure, temperature and relative
/// humidity, each from the history where it holds the hour and from the forecast where it doesn't.
struct WeatherAhead {
    let pressure: AheadLevels
    let temperature: AheadLevels
    let humidity: AheadLevels

    /// The levels of `weather` and `conditions`, the history's, over those of `forecast`'s readings
    /// whose source is the forecast, each giving its hour's level within `tolerance` before it.
    init(weather: HourlyLevels, conditions: ConditionLevels, forecast: [PressureReading], tolerance: TimeInterval) {
        let readings = forecast.filter { $0.source == .forecast }
        let forecastPressure = HourlyLevels(
            samples: readings.compactMap { Sample(source: $0.source, pressure: $0.pressure, date: $0.timestamp)?.timedValue },
            tolerance: tolerance
        )
        let forecastConditions = ConditionLevels(readings: readings.compactMap(\.conditionsReading), tolerance: tolerance)
        pressure = AheadLevels(history: weather, forecast: forecastPressure)
        temperature = AheadLevels(history: conditions[.temperature], forecast: forecastConditions[.temperature])
        humidity = AheadLevels(history: conditions[.relativeHumidity], forecast: forecastConditions[.relativeHumidity])
    }
}
