import BarometerService
import Foundation

/// The part of an Open-Meteo answer the app reads: the hours, the weather at each, the units the
/// values are in, and the ground's height at the place.
struct HourlyWeather: Decodable, Sendable {
    /// The hourly series.
    let hourly: HourlySeries
    /// The unit of each series.
    let hourlyUnits: HourlyUnits
    // Optional, so an answer without it still gives the weather: the height only feeds the travel
    // features, which go without it.
    /// The height above sea level, in meters, of the ground at the place asked about, from a
    /// 90-meter elevation model, or `nil` when the answer leaves it out or gives something other
    /// than a number.
    let elevation: Double?

    enum CodingKeys: String, CodingKey {
        case hourly
        case hourlyUnits = "hourly_units"
        case elevation
    }

    // The hours and units stay strict, as the weather can't be read without them; the height is
    // read leniently, so a height the source writes oddly (a string, null) costs the travel
    // features alone and never the weather.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hourly = try container.decode(HourlySeries.self, forKey: .hourly)
        hourlyUnits = try container.decode(HourlyUnits.self, forKey: .hourlyUnits)
        elevation = try? container.decodeIfPresent(Double.self, forKey: .elevation)
    }

    // A range rather than a DateInterval, so the forecast can keep every hour from one on without
    // an end, which a DateInterval would trap on for a start past its end.
    /// The readings this answer holds for `location` with an hour inside `hours`, in the answer's
    /// order, oldest first, leaving out hours with no pressure.
    ///
    /// Each reading carries the hour's ``/BarometerService/WeatherConditions``, a value the source
    /// has none for left `nil`, and the ground's height at the place when the answer gives it.
    ///
    /// - Parameters:
    ///   - source: The source each reading names: the weather source's own, or its forecast.
    ///   - location: Where the readings were taken; each reading carries it.
    ///   - hours: The hours to keep, by their start.
    /// - Throws: ``WeatherHistoryError/malformedResponse`` when the pressure, or a condition the
    ///   answer holds, is in another unit than the request asked for or has no unit, a series and
    ///   the hours differ in length, or an hour isn't a GMT date and time.
    func readings(
        of source: PressureSource,
        at location: Coordinate,
        in hours: some RangeExpression<Date>
    ) throws(WeatherHistoryError) -> [PressureReading] {
        guard hourly.isAligned, hourly.isIn(hourlyUnits) else {
            throw .malformedResponse
        }
        var readings: [PressureReading] = []
        for (index, time) in hourly.time.enumerated() {
            let timestamp = try Date(openMeteoHour: time)
            guard let pressure = hourly.pressureMSL[index], hours.contains(timestamp) else { continue }
            readings.append(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: timestamp,
                source: source,
                location: location,
                conditions: hourly.conditions(at: index),
                elevation: elevation.map { Measurement(value: $0, unit: .meters) }
            ))
        }
        return readings
    }
}

extension HourlyWeather {
    /// The query items every request for the hourly weather at `location` carries: the place, the
    /// variables, the units they come back in, and GMT as the zone of the hours.
    ///
    /// - Parameter location: The place to ask about, sent as given to two decimal places.
    static func query(at location: Coordinate) -> [URLQueryItem] {
        [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", location.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", location.longitude)),
            URLQueryItem(name: "hourly", value: HourlySeries.requestedVariables),
            URLQueryItem(name: "temperature_unit", value: "celsius"),
            URLQueryItem(name: "wind_speed_unit", value: "kmh"),
            URLQueryItem(name: "precipitation_unit", value: "mm"),
            URLQueryItem(name: "timezone", value: "GMT")
        ]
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
///
/// The hours and the pressure are required. Each condition's series is `nil` when the answer leaves
/// it out, and reads as `nil` at every hour, so an answer without one condition still gives the
/// pressure and the rest.
struct HourlySeries: Decodable, Sendable {
    /// The start of each hour, in GMT, as "2026-12-14T15:00".
    let time: [String]
    /// The pressure reduced to mean sea level, in hectopascals.
    let pressureMSL: [Double?]
    /// The air temperature two meters above the ground, in degrees Celsius.
    let temperature: [Double?]?
    /// The relative humidity two meters above the ground, in percent.
    let relativeHumidity: [Double?]?
    /// The dew point two meters above the ground, in degrees Celsius.
    let dewPoint: [Double?]?
    /// The apparent temperature, in degrees Celsius.
    let apparentTemperature: [Double?]?
    /// The water that fell in the hour before, in millimeters.
    let precipitation: [Double?]?
    /// The sky clouds cover, in percent.
    let cloudCover: [Double?]?
    /// The mean wind speed ten meters above the ground, in kilometers an hour.
    let windSpeed: [Double?]?
    /// The fastest gusts in the hour before, ten meters above the ground, in kilometers an hour.
    let windGusts: [Double?]?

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

    // Kept as nil rather than filled with an array of nils when decoded, so the unit check can tell
    // a series the answer left out from one it holds.
    /// The series this answer holds, by name: the pressure, and each condition it doesn't leave out.
    private var series: [CodingKeys: [Double?]] {
        let conditions: [CodingKeys: [Double?]?] = [
            .temperature: temperature,
            .relativeHumidity: relativeHumidity,
            .dewPoint: dewPoint,
            .apparentTemperature: apparentTemperature,
            .precipitation: precipitation,
            .cloudCover: cloudCover,
            .windSpeed: windSpeed,
            .windGusts: windGusts
        ]
        return conditions.compactMapValues { $0 }.merging([.pressureMSL: pressureMSL]) { $1 }
    }

    /// The hourly variables a request asks for, as the source names them, comma-separated.
    static var requestedVariables: String {
        CodingKeys.allCases.filter { $0 != .time }.map { $0.rawValue }.joined(separator: ",")
    }

    /// Whether every series the answer holds has a value, or a `nil`, for each hour.
    var isAligned: Bool {
        series.values.allSatisfy { $0.count == time.count }
    }

    /// Whether `units` names the unit the request asked for for every series the answer holds.
    func isIn(_ units: HourlyUnits) -> Bool {
        series.keys.allSatisfy { units.unit(of: $0) == HourlyUnits.requested[$0] }
    }

    /// The weather besides the pressure at the hour at `index`, in the units the request asks for.
    ///
    /// - Parameter index: An index of ``time``, which every series shares once ``isAligned``.
    func conditions(at index: Int) -> WeatherConditions {
        WeatherConditions(
            temperature: temperature?[index].map { Measurement(value: $0, unit: .celsius) },
            relativeHumidity: relativeHumidity?[index],
            dewPoint: dewPoint?[index].map { Measurement(value: $0, unit: .celsius) },
            apparentTemperature: apparentTemperature?[index].map { Measurement(value: $0, unit: .celsius) },
            windSpeed: windSpeed?[index].map { Measurement(value: $0, unit: .kilometersPerHour) },
            windGusts: windGusts?[index].map { Measurement(value: $0, unit: .kilometersPerHour) },
            precipitation: precipitation?[index].map { Measurement(value: $0, unit: .millimeters) },
            cloudCover: cloudCover?[index]
        )
    }
}

// Checked rather than trusted: the values are kept as numbers without their units, so an answer in
// Fahrenheit or miles an hour would be kept as though it were in Celsius or kilometers an hour.
/// The unit of each hourly series of an Open-Meteo answer, as it writes them, by the series' names.
struct HourlyUnits: Decodable, Sendable, Hashable {
    /// The unit of each series, by the name the source gives it.
    private let units: [String: String]

    init(from decoder: any Decoder) throws {
        units = try decoder.singleValueContainer().decode([String: String].self)
    }

    /// The unit the answer names for `series`, or `nil` when it names none.
    func unit(of series: HourlySeries.CodingKeys) -> String? {
        units[series.rawValue]
    }

    /// The units a request asks for: hectopascals, degrees Celsius, percent, millimeters and
    /// kilometers an hour.
    static let requested: [HourlySeries.CodingKeys: String] = [
        .pressureMSL: "hPa",
        .temperature: "°C",
        .relativeHumidity: "%",
        .dewPoint: "°C",
        .apparentTemperature: "°C",
        .precipitation: "mm",
        .cloudCover: "%",
        .windSpeed: "km/h",
        .windGusts: "km/h"
    ]
}
