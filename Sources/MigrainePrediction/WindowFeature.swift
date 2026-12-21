import TrainingSetModule

/// One number of the weather around an hour that a ``MigraineMatch`` compares: the weather's
/// pressure, temperature and relative humidity over the day before the hour and the day after it.
public enum WindowFeature: String, CaseIterable, Hashable, Sendable, Codable {
    /// The pressure's change over the last 3 hours, in hectopascals.
    case pressureChangeLast3Hours
    /// The pressure's change over the last 6 hours, in hectopascals.
    case pressureChangeLast6Hours
    /// The pressure's change over the last 12 hours, in hectopascals.
    case pressureChangeLast12Hours
    /// The pressure's change over the last 24 hours, in hectopascals.
    case pressureChangeLast24Hours
    /// The pressure's change over the next 6 hours, in hectopascals.
    case pressureChangeNext6Hours
    /// The pressure's change over the next 12 hours, in hectopascals.
    case pressureChangeNext12Hours
    /// The pressure's change over the next 24 hours, in hectopascals.
    case pressureChangeNext24Hours
    /// The lowest pressure of the next 24 hours less the hour's, in hectopascals.
    case pressureLowNext24Hours
    /// The lowest pressure of the next 24 hours, in hectopascals.
    case pressureLowLevel
    /// The temperature's change over the last 3 hours, in degrees Celsius.
    case temperatureChangeLast3Hours
    /// The temperature's change over the last 6 hours, in degrees Celsius.
    case temperatureChangeLast6Hours
    /// The temperature's change over the last 12 hours, in degrees Celsius.
    case temperatureChangeLast12Hours
    /// The temperature's change over the last 24 hours, in degrees Celsius.
    case temperatureChangeLast24Hours
    /// The temperature's change over the next 6 hours, in degrees Celsius.
    case temperatureChangeNext6Hours
    /// The temperature's change over the next 12 hours, in degrees Celsius.
    case temperatureChangeNext12Hours
    /// The temperature's change over the next 24 hours, in degrees Celsius.
    case temperatureChangeNext24Hours
    /// The relative humidity's change over the last 3 hours, in percent.
    case humidityChangeLast3Hours
    /// The relative humidity's change over the last 6 hours, in percent.
    case humidityChangeLast6Hours
    /// The relative humidity's change over the last 12 hours, in percent.
    case humidityChangeLast12Hours
    /// The relative humidity's change over the last 24 hours, in percent.
    case humidityChangeLast24Hours
    /// The relative humidity's change over the next 6 hours, in percent.
    case humidityChangeNext6Hours
    /// The relative humidity's change over the next 12 hours, in percent.
    case humidityChangeNext12Hours
    /// The relative humidity's change over the next 24 hours, in percent.
    case humidityChangeNext24Hours

    /// The number in `features`, or `nil` when they don't hold it.
    ///
    /// - Parameter features: An hour's features.
    /// - Returns: The number, in the feature's unit.
    public func value(in features: TrainingExample.Features) -> Double? {
        Self.keyPaths[self].flatMap { features[keyPath: $0] }
    }

    /// Whether the feature reads the day after the hour, which for now comes from the forecast: the
    /// changes over the next hours and the low ahead.
    public var isAhead: Bool {
        switch self {
        case .pressureChangeNext6Hours, .pressureChangeNext12Hours, .pressureChangeNext24Hours, .pressureLowNext24Hours, .pressureLowLevel,
             .temperatureChangeNext6Hours, .temperatureChangeNext12Hours, .temperatureChangeNext24Hours,
             .humidityChangeNext6Hours, .humidityChangeNext12Hours, .humidityChangeNext24Hours:
            true
        case .pressureChangeLast3Hours, .pressureChangeLast6Hours, .pressureChangeLast12Hours, .pressureChangeLast24Hours,
             .temperatureChangeLast3Hours, .temperatureChangeLast6Hours, .temperatureChangeLast12Hours, .temperatureChangeLast24Hours,
             .humidityChangeLast3Hours, .humidityChangeLast6Hours, .humidityChangeLast12Hours, .humidityChangeLast24Hours:
            false
        }
    }

    // A table rather than a switch: each feature is where its number sits in the features, which
    // reads as a declaration, and a missing row is a nil the tests of every feature would catch.
    private static let keyPaths: [WindowFeature: KeyPath<TrainingExample.Features, Double?> & Sendable] = [
        .pressureChangeLast3Hours: \.weather.threeHourChange,
        .pressureChangeLast6Hours: \.weather.sixHourChange,
        .pressureChangeLast12Hours: \.weather.twelveHourChange,
        .pressureChangeLast24Hours: \.weather.twentyFourHourChange,
        .pressureChangeNext6Hours: \.forecast.pressure?.sixHourChange,
        .pressureChangeNext12Hours: \.forecast.pressure?.twelveHourChange,
        .pressureChangeNext24Hours: \.forecast.pressure?.twentyFourHourChange,
        .pressureLowNext24Hours: \.forecast.pressureLow?.change,
        .pressureLowLevel: \.pressureLowLevel,
        .temperatureChangeLast3Hours: \.conditions.temperature?.threeHourChange,
        .temperatureChangeLast6Hours: \.conditions.temperature?.sixHourChange,
        .temperatureChangeLast12Hours: \.conditions.temperature?.twelveHourChange,
        .temperatureChangeLast24Hours: \.conditions.temperature?.twentyFourHourChange,
        .temperatureChangeNext6Hours: \.forecast.temperature?.sixHourChange,
        .temperatureChangeNext12Hours: \.forecast.temperature?.twelveHourChange,
        .temperatureChangeNext24Hours: \.forecast.temperature?.twentyFourHourChange,
        .humidityChangeLast3Hours: \.conditions.relativeHumidity?.threeHourChange,
        .humidityChangeLast6Hours: \.conditions.relativeHumidity?.sixHourChange,
        .humidityChangeLast12Hours: \.conditions.relativeHumidity?.twelveHourChange,
        .humidityChangeLast24Hours: \.conditions.relativeHumidity?.twentyFourHourChange,
        .humidityChangeNext6Hours: \.forecast.relativeHumidity?.sixHourChange,
        .humidityChangeNext12Hours: \.forecast.relativeHumidity?.twelveHourChange,
        .humidityChangeNext24Hours: \.forecast.relativeHumidity?.twentyFourHourChange
    ]
}

extension TrainingExample.Features {
    /// The pressure at the low of the next 24 hours: the weather's level now and its change to the
    /// low.
    fileprivate var pressureLowLevel: Double? {
        forecast.pressureLow.map { weather.level + $0.change }
    }
}
