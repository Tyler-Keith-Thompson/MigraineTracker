import BarometerService
import Foundation
import PressureHistory

/// One of the weather conditions the features hold beside the pressure, and how a value of it is
/// read: in a fixed unit, and only when it could be real.
enum ConditionVariable: CaseIterable {
    case temperature
    case dewPoint
    case apparentTemperature
    case relativeHumidity
    case cloudCover
    case windSpeed
    case windGusts
    case precipitation

    /// The value of the variable `conditions` holds, in degrees Celsius, percent, kilometers an hour
    /// or millimeters, or `nil` when it holds none or a damaged one.
    func value(in conditions: WeatherConditions) -> Double? {
        let value: Double? = switch self {
        case .temperature: conditions.temperature?.converted(to: .celsius).value
        case .dewPoint: conditions.dewPoint?.converted(to: .celsius).value
        case .apparentTemperature: conditions.apparentTemperature?.converted(to: .celsius).value
        case .relativeHumidity: conditions.relativeHumidity
        case .cloudCover: conditions.cloudCover
        case .windSpeed: conditions.windSpeed?.converted(to: .kilometersPerHour).value
        case .windGusts: conditions.windGusts?.converted(to: .kilometersPerHour).value
        case .precipitation: conditions.precipitation?.converted(to: .millimeters).value
        }
        return value.flatMap { plausible.contains($0) ? $0 : nil }
    }

    // Wide of anything measured at the surface (-89 °C to 57 °C, gusts of 408 km/h, 305 mm of rain in
    // an hour), so no real value is dropped, and narrow enough that a damaged one can't overflow a
    // sum or a deviation. A range holds no NaN, and these hold no infinity.
    /// The values the variable may have and count; any other is damaged.
    private var plausible: ClosedRange<Double> {
        switch self {
        case .temperature, .dewPoint, .apparentTemperature: -100 ... 100
        case .relativeHumidity, .cloudCover: 0 ... 100
        case .windSpeed, .windGusts: 0 ... 500
        case .precipitation: 0 ... 500
        }
    }
}

/// Each weather condition's value at each whole hour it has one for, read from the weather source's
/// readings as their pressure is: the latest taken at the hour or in the weather's tolerance before
/// it, the lowest of those taken at the same moment.
struct ConditionLevels {
    // Each variable a series of its own, rather than all taken from the reading that gives the hour's
    // pressure: a reading kept before the app asked for the conditions can share its moment with one
    // that has them, and the levels mustn't depend on which comes first.
    private let levels: [ConditionVariable: HourlyLevels]

    /// The levels `readings` give, with `tolerance` before each hour.
    ///
    /// - Complexity: O(*n*) for *n* readings, in any order.
    init(readings: [ConditionsReading], tolerance: TimeInterval) {
        levels = Dictionary(uniqueKeysWithValues: ConditionVariable.allCases.map { variable in
            let values = readings.compactMap { reading in
                variable.value(in: reading.conditions).map { TimedValue(time: reading.time, value: $0) }
            }
            return (variable, HourlyLevels(samples: values, tolerance: tolerance))
        })
    }

    /// The levels of `variable`.
    subscript(variable: ConditionVariable) -> HourlyLevels {
        // Never empty-handed: init makes levels for every variable. Levels of no value stand in
        // rather than a force unwrap.
        levels[variable] ?? HourlyLevels(samples: [], tolerance: 0)
    }
}

/// A weather reading's conditions and when it was taken, from an entry of the history.
struct ConditionsReading {
    /// When the reading was taken, in seconds since 1970.
    let time: TimeInterval
    /// The rest of the hour's weather the reading carries.
    let conditions: WeatherConditions
}

extension PressureReading {
    /// The reading's conditions, or `nil` when it has none or its date is damaged.
    var conditionsReading: ConditionsReading? {
        guard let conditions, Sample.dates.contains(timestamp.timeIntervalSince1970) else {
            return nil
        }
        return ConditionsReading(time: timestamp.timeIntervalSince1970, conditions: conditions)
    }
}

extension PressureHistoryEntry {
    // Only readings carry conditions: the history sums up only the barometer's hours.
    /// The conditions of a weather reading that has them, or `nil` for any other entry and for a
    /// reading whose date is damaged.
    var conditionsReading: ConditionsReading? {
        guard case .reading(let reading) = self, reading.source == .weather else {
            return nil
        }
        return reading.conditionsReading
    }
}
