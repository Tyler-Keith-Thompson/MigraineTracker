import BarometerService
import Foundation

/// The part of an Open-Meteo answer the app reads: the hours and the sea-level pressure at each.
struct HourlyPressure: Decodable, Sendable {
    /// The hourly series.
    let hourly: HourlySeries

    /// The readings this answer holds for `location` with an hour inside `interval`, oldest first,
    /// leaving out hours with no value.
    ///
    /// - Parameters:
    ///   - location: Where the readings were taken; each reading carries it.
    ///   - interval: The hours to keep: those at or after its start and before its end.
    /// - Throws: ``WeatherHistoryError/malformedResponse`` when the arrays differ in length or an hour
    ///   isn't a GMT date and time.
    func readings(at location: Coordinate, in interval: DateInterval) throws(WeatherHistoryError) -> [PressureReading] {
        guard hourly.time.count == hourly.pressureMSL.count else {
            throw .malformedResponse
        }
        var readings: [PressureReading] = []
        for (time, pressure) in zip(hourly.time, hourly.pressureMSL) {
            let timestamp = try Date(openMeteoHour: time)
            guard let pressure, timestamp >= interval.start, timestamp < interval.end else { continue }
            readings.append(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: timestamp,
                source: .weather,
                location: location
            ))
        }
        return readings
    }
}

extension Date {
    // Open-Meteo writes an hour as ISO 8601 without seconds or a zone ("2026-12-14T15:00"), in the
    // zone the request asked for, GMT here; completed with both, it parses as ISO 8601's full form.
    /// The start of the hour `text` names, in GMT.
    ///
    /// - Throws: ``WeatherHistoryError/malformedResponse`` when `text` isn't a date and a time of
    ///   day, "yyyy-MM-ddTHH:mm".
    fileprivate init(openMeteoHour text: String) throws(WeatherHistoryError) {
        guard let date = try? Date("\(text):00Z", strategy: .iso8601) else {
            throw .malformedResponse
        }
        self = date
    }
}

// Beside HourlyPressure rather than inside it, so its coding keys nest only one level deep.
/// The hourly series of an Open-Meteo answer: two arrays of the same length, one entry per hour.
struct HourlySeries: Decodable, Sendable {
    /// The start of each hour, in GMT, as "2026-12-14T15:00".
    let time: [String]
    /// The pressure reduced to mean sea level at each hour, in hectopascals, or `nil` for an hour the
    /// source has no value for.
    let pressureMSL: [Double?]

    enum CodingKeys: String, CodingKey {
        case time
        case pressureMSL = "pressure_msl"
    }
}
