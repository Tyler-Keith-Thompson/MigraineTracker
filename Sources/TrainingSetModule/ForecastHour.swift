import Foundation

extension TrainingSet {
    // Features rather than an example: an hour still to come has no label, and the model never
    // learns from the forecast's guesses. The same Features type, so a rule read over the history's
    // hours (Insights' hunches) reads the forecast's hours the same way.
    /// An hour the forecast gives that the history doesn't hold yet, with the weather features the
    /// forecast and the history before it give at that hour.
    ///
    /// Its pressure and its changes come from the history where it holds the earlier hour and from
    /// the forecast where it doesn't, as ``TrainingExample/ForecastFeatures`` reads them: the 24-hour
    /// change at an hour 5 hours ahead is the forecast's pressure then less the history's 19 hours
    /// ago. Only the weather's pressure (``TrainingExample/Features/weather``), its temperature and
    /// its relative humidity (``TrainingExample/WeatherConditionsFeatures/temperature`` and
    /// ``TrainingExample/WeatherConditionsFeatures/relativeHumidity``) are given, each with its level
    /// at the hour; every other feature is missing, the barometer's included, as the forecast says
    /// nothing of them.
    public struct ForecastHour: Hashable, Sendable {
        /// The whole hour.
        public let hour: Date
        /// The weather features at the hour.
        public let features: TrainingExample.Features

        /// An hour of the forecast as given.
        ///
        /// - Parameters:
        ///   - hour: The whole hour.
        ///   - features: The weather features at the hour.
        public init(hour: Date, features: TrainingExample.Features) {
            self.hour = hour
            self.features = features
        }

        /// The hour `hour` of `ahead`, or `nil` when it has no pressure then.
        init?(_ ahead: WeatherAhead, at hour: Int) {
            guard let weather = TrainingExample.SeriesFeatures(levels: ahead.pressure, at: hour) else {
                return nil
            }
            self.init(
                hour: Date(timeIntervalSince1970: HourlyLevels.time(ofHour: hour)),
                features: TrainingExample.Features(
                    weather: weather,
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(levels: ahead.temperature, at: hour),
                        relativeHumidity: TrainingExample.ConditionFeatures(levels: ahead.humidity, at: hour)
                    )
                )
            )
        }
    }
}

extension WeatherAhead {
    /// The hours the forecast gives a pressure for and the history doesn't, earliest first.
    var forecastOnlyHours: [Int] {
        pressure.forecast.hours.filter { pressure.history[$0] == nil }.sorted()
    }
}
