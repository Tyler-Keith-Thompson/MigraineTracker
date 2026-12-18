import BarometerService
import Foundation
import PressureHistory

/// One of the air quality values the features hold, and how a value of it is read: only when it
/// could be real.
enum AirQualityVariable: Int, CaseIterable {
    // In the order of AirQuality's values, which `value(in:)` reads by the raw value.
    case pm25
    case pm10
    case ozone
    case nitrogenDioxide
    case usAirQualityIndex
    case alderPollen
    case birchPollen
    case grassPollen
    case mugwortPollen
    case olivePollen
    case ragweedPollen

    /// The value of the variable `airQuality` holds, in micrograms or grains per cubic meter or as
    /// the index, or `nil` when it holds none or a damaged one.
    func value(in airQuality: AirQuality) -> Double? {
        let value = airQuality.values[rawValue]
        return value.flatMap { plausible.contains($0) ? $0 : nil }
    }

    // Wide of anything measured (PM2.5 near 1,000 µg/m³ in the worst wildfire smoke, an index that
    // the EPA's scale ends at 500 but a model can pass, birch pollen past 10,000 grains), so no real
    // value is dropped, and narrow enough that a damaged one can't overflow a sum or a deviation. A
    // range holds no NaN, and these hold no infinity.
    /// The values the variable may have and count; any other is damaged.
    private var plausible: ClosedRange<Double> {
        switch self {
        case .pm25, .pm10, .ozone, .nitrogenDioxide: 0 ... 5_000
        case .usAirQualityIndex: 0 ... 1_000
        case .alderPollen, .birchPollen, .grassPollen, .mugwortPollen, .olivePollen, .ragweedPollen: 0 ... 100_000
        }
    }
}

/// Each air quality value at each whole hour it has one for, read from the weather source's readings
/// as their pressure is: the latest taken at the hour or in the weather's tolerance before it, the
/// lowest of those taken at the same moment.
struct AirQualityLevels {
    // Each variable a series of its own, as the conditions' are: a reading kept before the app asked
    // about the air can share its moment with one that has it, and the levels mustn't depend on
    // which comes first.
    private let levels: [AirQualityVariable: HourlyLevels]

    /// The levels `readings` give, with `tolerance` before each hour.
    ///
    /// - Complexity: O(*n*) for *n* readings, in any order.
    init(readings: [AirQualityTimedReading], tolerance: TimeInterval) {
        levels = Dictionary(uniqueKeysWithValues: AirQualityVariable.allCases.map { variable in
            let values = readings.compactMap { reading in
                variable.value(in: reading.airQuality).map { TimedValue(time: reading.time, value: $0) }
            }
            return (variable, HourlyLevels(samples: values, tolerance: tolerance))
        })
    }

    /// The levels of `variable`.
    subscript(variable: AirQualityVariable) -> HourlyLevels {
        // Never empty-handed: init makes levels for every variable. Levels of no value stand in
        // rather than a force unwrap.
        levels[variable] ?? HourlyLevels(samples: [], tolerance: 0)
    }
}

/// A weather reading's air quality and when it was taken, from an entry of the history.
struct AirQualityTimedReading {
    /// When the reading was taken, in seconds since 1970.
    let time: TimeInterval
    /// The air at the hour the reading carries.
    let airQuality: AirQuality
}

extension AirQuality {
    /// Every value, in the order of AirQualityVariable's cases.
    fileprivate var values: [Double?] {
        [pm25, pm10, ozone, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]
    }
}

extension PressureHistoryEntry {
    // Only readings carry air quality: the history sums up only the barometer's hours.
    /// The air quality of a weather reading that has it, or `nil` for any other entry and for a
    /// reading whose date is damaged.
    var airQualityReading: AirQualityTimedReading? {
        guard case .reading(let reading) = self, reading.source == .weather, let airQuality = reading.airQuality,
              Sample.dates.contains(reading.timestamp.timeIntervalSince1970)
        else {
            return nil
        }
        return AirQualityTimedReading(time: reading.timestamp.timeIntervalSince1970, airQuality: airQuality)
    }
}
