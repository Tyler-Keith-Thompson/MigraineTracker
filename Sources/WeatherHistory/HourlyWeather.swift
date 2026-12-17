import BarometerService
import Foundation

/// The part of an Open-Meteo answer the app reads: the hours, the weather at each, and the units
/// the values are in.
struct HourlyWeather: Decodable, Sendable {
    /// The hourly series.
    let hourly: HourlySeries
    /// The unit of each series.
    let hourlyUnits: HourlyUnits

    enum CodingKeys: String, CodingKey {
        case hourly
        case hourlyUnits = "hourly_units"
    }

    /// The readings this answer holds for `location` with an hour inside `interval`, oldest first,
    /// leaving out hours with no pressure.
    ///
    /// Each reading carries the hour's ``/BarometerService/WeatherConditions``, a value the source
    /// has none for left `nil`.
    ///
    /// - Parameters:
    ///   - location: Where the readings were taken; each reading carries it.
    ///   - interval: The hours to keep: those at or after its start and before its end.
    /// - Throws: ``WeatherHistoryError/malformedResponse`` when a series is in another unit than
    ///   the request asked for, a series and the hours differ in length, or an hour isn't a GMT date
    ///   and time.
    func readings(at location: Coordinate, in interval: DateInterval) throws(WeatherHistoryError) -> [PressureReading] {
        guard hourlyUnits == .requested, hourly.isAligned else {
            throw .malformedResponse
        }
        var readings: [PressureReading] = []
        for (index, time) in hourly.time.enumerated() {
            let timestamp = try Date(openMeteoHour: time)
            guard let pressure = hourly.pressureMSL[index], timestamp >= interval.start, timestamp < interval.end else { continue }
            readings.append(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: timestamp,
                source: .weather,
                location: location,
                conditions: hourly.conditions(at: index)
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

// Beside HourlyWeather rather than inside it, so its coding keys nest only one level deep.
/// The hourly series of an Open-Meteo answer: arrays of the same length, one entry per hour, each
/// entry `nil` for an hour the source has no value for.
struct HourlySeries: Decodable, Sendable {
    /// The start of each hour, in GMT, as "2026-12-14T15:00".
    let time: [String]
    /// The pressure reduced to mean sea level, in hectopascals.
    let pressureMSL: [Double?]
    /// The air temperature two meters above the ground, in degrees Celsius.
    let temperature: [Double?]
    /// The relative humidity two meters above the ground, in percent.
    let relativeHumidity: [Double?]
    /// The dew point two meters above the ground, in degrees Celsius.
    let dewPoint: [Double?]
    /// The apparent temperature, in degrees Celsius.
    let apparentTemperature: [Double?]
    /// The water that fell in the hour before, in millimeters.
    let precipitation: [Double?]
    /// The sky clouds cover, in percent.
    let cloudCover: [Double?]
    /// The mean wind speed ten meters above the ground, in kilometers an hour.
    let windSpeed: [Double?]
    /// The fastest gusts in the hour before, ten meters above the ground, in kilometers an hour.
    let windGusts: [Double?]

    // The request asks for every series but the time by these names (`requestedVariables`), so the
    // two never disagree.
    enum CodingKeys: String, CodingKey, CaseIterable {
        case time
        case pressureMSL = "pressure_msl"
        case temperature = "temperature_2m"
        case relativeHumidity = "relative_humidity_2m"
        case dewPoint = "dew_point_2m"
        case apparentTemperature = "apparent_temperature"
        case precipitation
        case cloudCover = "cloud_cover"
        case windSpeed = "wind_speed_10m"
        case windGusts = "wind_gusts_10m"
    }

    /// The hourly variables a request asks for, as the source names them, comma-separated.
    static var requestedVariables: String {
        CodingKeys.allCases.filter { $0 != .time }.map { $0.rawValue }.joined(separator: ",")
    }

    /// Whether every series has a value, or a `nil`, for each hour.
    var isAligned: Bool {
        [pressureMSL, temperature, relativeHumidity, dewPoint, apparentTemperature, precipitation, cloudCover, windSpeed, windGusts]
            .allSatisfy { $0.count == time.count }
    }

    /// The weather besides the pressure at the hour at `index`, in the units the request asks for.
    ///
    /// - Parameter index: An index of ``time``, which every series shares once ``isAligned``.
    func conditions(at index: Int) -> WeatherConditions {
        WeatherConditions(
            temperature: temperature[index].map { Measurement(value: $0, unit: .celsius) },
            relativeHumidity: relativeHumidity[index],
            dewPoint: dewPoint[index].map { Measurement(value: $0, unit: .celsius) },
            apparentTemperature: apparentTemperature[index].map { Measurement(value: $0, unit: .celsius) },
            windSpeed: windSpeed[index].map { Measurement(value: $0, unit: .kilometersPerHour) },
            windGusts: windGusts[index].map { Measurement(value: $0, unit: .kilometersPerHour) },
            precipitation: precipitation[index].map { Measurement(value: $0, unit: .millimeters) },
            cloudCover: cloudCover[index]
        )
    }
}

// Checked rather than trusted: the values are kept as numbers without their units, so an answer in
// Fahrenheit or miles an hour would be kept as though it were in Celsius or kilometers an hour.
/// The unit of each hourly series of an Open-Meteo answer, as it writes them.
struct HourlyUnits: Decodable, Sendable, Hashable {
    let pressureMSL: String
    let temperature: String
    let relativeHumidity: String
    let dewPoint: String
    let apparentTemperature: String
    let precipitation: String
    let cloudCover: String
    let windSpeed: String
    let windGusts: String

    enum CodingKeys: String, CodingKey {
        case pressureMSL = "pressure_msl"
        case temperature = "temperature_2m"
        case relativeHumidity = "relative_humidity_2m"
        case dewPoint = "dew_point_2m"
        case apparentTemperature = "apparent_temperature"
        case precipitation
        case cloudCover = "cloud_cover"
        case windSpeed = "wind_speed_10m"
        case windGusts = "wind_gusts_10m"
    }

    /// The units a request asks for: hectopascals, degrees Celsius, percent, millimeters and
    /// kilometers an hour.
    static let requested = HourlyUnits(
        pressureMSL: "hPa",
        temperature: "°C",
        relativeHumidity: "%",
        dewPoint: "°C",
        apparentTemperature: "°C",
        precipitation: "mm",
        cloudCover: "%",
        windSpeed: "km/h",
        windGusts: "km/h"
    )
}
