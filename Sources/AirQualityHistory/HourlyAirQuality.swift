import BarometerService
import Foundation

/// The part of an Open-Meteo air quality answer the app reads: the hours, the air at each, and the
/// units the values are in.
struct HourlyAirQuality: Decodable, Sendable {
    /// The hourly series.
    let hourly: AirQualitySeries
    /// The unit of each series.
    let hourlyUnits: AirQualityUnits

    enum CodingKeys: String, CodingKey {
        case hourly
        case hourlyUnits = "hourly_units"
    }

    /// The air quality this answer holds for each hour inside `interval`, oldest first.
    ///
    /// Every hour of the answer inside the interval gives a reading, those the source has no value
    /// at all for included, as it has no pollen outside Europe.
    ///
    /// - Parameter interval: The hours to keep: those at or after its start and before its end.
    /// - Throws: ``AirQualityHistoryError/malformedResponse`` when a series the answer holds is in
    ///   another unit than the source's own or has no unit, a series and the hours differ in length,
    ///   an hour isn't a GMT date and time, or an hour comes twice.
    func readings(in interval: DateInterval) throws(AirQualityHistoryError) -> [AirQualityReading] {
        guard hourly.isAligned, hourly.isIn(hourlyUnits) else {
            throw .malformedResponse
        }
        // An hour given twice could give two airs for it, and nothing says which is the source's;
        // the source never sends one, so such an answer isn't the one asked for.
        var seen: Set<Date> = []
        var readings: [AirQualityReading] = []
        for (index, time) in hourly.time.enumerated() {
            let timestamp = try Date(openMeteoHour: time)
            guard seen.insert(timestamp).inserted else {
                throw .malformedResponse
            }
            guard timestamp >= interval.start, timestamp < interval.end else { continue }
            readings.append(AirQualityReading(timestamp: timestamp, airQuality: hourly.airQuality(at: index)))
        }
        return readings
    }
}

extension Date {
    // Written again rather than shared with WeatherHistory, whose answers write hours alike: the two
    // services know nothing of each other, and the lines are few.
    // Open-Meteo writes an hour as ISO 8601 without seconds or a zone ("2026-12-14T15:00"), in the
    // zone the request asked for, GMT here; completed with both, it parses as ISO 8601's full form.
    /// The start of the hour `text` names, in GMT.
    ///
    /// - Throws: ``AirQualityHistoryError/malformedResponse`` when `text` isn't a date and a time of
    ///   day, "yyyy-MM-ddTHH:mm".
    fileprivate init(openMeteoHour text: String) throws(AirQualityHistoryError) {
        guard let date = try? Date("\(text):00Z", strategy: .iso8601) else {
            throw .malformedResponse
        }
        self = date
    }
}

// Beside HourlyAirQuality rather than inside it, so its coding keys nest only one level deep.
/// The hourly series of an Open-Meteo air quality answer: arrays of the same length, one entry per
/// hour, each entry `nil` for an hour the source has no value for.
///
/// The hours are required. Each value's series is `nil` when the answer leaves it out, and reads as
/// `nil` at every hour, so an answer without one still gives the rest.
struct AirQualitySeries: Decodable, Sendable {
    /// The start of each hour, in GMT, as "2026-12-14T15:00".
    let time: [String]
    /// Particulate matter under 2.5 micrometers, in micrograms per cubic meter.
    let pm25: [Double?]?
    /// Particulate matter under 10 micrometers, in micrograms per cubic meter.
    let pm10: [Double?]?
    /// The ozone, in micrograms per cubic meter.
    let ozone: [Double?]?
    /// The nitrogen dioxide, in micrograms per cubic meter.
    let nitrogenDioxide: [Double?]?
    /// The US Air Quality Index.
    let usAirQualityIndex: [Double?]?
    /// The alder pollen, in grains per cubic meter.
    let alderPollen: [Double?]?
    /// The birch pollen, in grains per cubic meter.
    let birchPollen: [Double?]?
    /// The grass pollen, in grains per cubic meter.
    let grassPollen: [Double?]?
    /// The mugwort pollen, in grains per cubic meter.
    let mugwortPollen: [Double?]?
    /// The olive pollen, in grains per cubic meter.
    let olivePollen: [Double?]?
    /// The ragweed pollen, in grains per cubic meter.
    let ragweedPollen: [Double?]?

    // The request asks for every series but the time by these names (`requestedVariables`), so the
    // two never disagree.
    enum CodingKeys: String, CodingKey, CaseIterable {
        case time
        case pm25 = "pm2_5"
        case pm10
        case ozone
        case nitrogenDioxide = "nitrogen_dioxide"
        case usAirQualityIndex = "us_aqi"
        case alderPollen = "alder_pollen"
        case birchPollen = "birch_pollen"
        case grassPollen = "grass_pollen"
        case mugwortPollen = "mugwort_pollen"
        case olivePollen = "olive_pollen"
        case ragweedPollen = "ragweed_pollen"
    }

    // Kept as nil rather than filled with an array of nils when decoded, so the unit check can tell
    // a series the answer left out from one it holds.
    /// The series this answer holds, by name: each it doesn't leave out.
    private var series: [CodingKeys: [Double?]] {
        let series: [CodingKeys: [Double?]?] = [
            .pm25: pm25,
            .pm10: pm10,
            .ozone: ozone,
            .nitrogenDioxide: nitrogenDioxide,
            .usAirQualityIndex: usAirQualityIndex,
            .alderPollen: alderPollen,
            .birchPollen: birchPollen,
            .grassPollen: grassPollen,
            .mugwortPollen: mugwortPollen,
            .olivePollen: olivePollen,
            .ragweedPollen: ragweedPollen
        ]
        return series.compactMapValues { $0 }
    }

    /// The hourly variables a request asks for, as the source names them, comma-separated.
    static var requestedVariables: String {
        CodingKeys.allCases.filter { $0 != .time }.map { $0.rawValue }.joined(separator: ",")
    }

    /// Whether every series the answer holds has a value, or a `nil`, for each hour.
    var isAligned: Bool {
        series.values.allSatisfy { $0.count == time.count }
    }

    /// Whether `units` names one of the source's spellings of its unit for every series the answer
    /// holds.
    func isIn(_ units: AirQualityUnits) -> Bool {
        series.keys.allSatisfy { key in units.unit(of: key).map { AirQualityUnits.expected[key, default: []].contains($0) } ?? false }
    }

    /// The air at the hour at `index`.
    ///
    /// - Parameter index: An index of ``time``, which every series shares once ``isAligned``.
    func airQuality(at index: Int) -> AirQuality {
        AirQuality(
            pm25: pm25?[index],
            pm10: pm10?[index],
            ozone: ozone?[index],
            nitrogenDioxide: nitrogenDioxide?[index],
            usAirQualityIndex: usAirQualityIndex?[index],
            alderPollen: alderPollen?[index],
            birchPollen: birchPollen?[index],
            grassPollen: grassPollen?[index],
            mugwortPollen: mugwortPollen?[index],
            olivePollen: olivePollen?[index],
            ragweedPollen: ragweedPollen?[index]
        )
    }
}

// Checked rather than trusted: the values are kept as numbers without their units, so an answer in
// parts per billion would be kept as though it were in micrograms per cubic meter. The air quality
// API takes no unit parameters, so these are the units it gives.
/// The unit of each hourly series of an Open-Meteo air quality answer, as it writes them, by the
/// series' names.
struct AirQualityUnits: Decodable, Sendable, Hashable {
    /// The unit of each series, by the name the source gives it.
    private let units: [String: String]

    init(from decoder: any Decoder) throws {
        units = try decoder.singleValueContainer().decode([String: String].self)
    }

    /// The unit the answer names for `series`, or `nil` when it names none.
    func unit(of series: AirQualitySeries.CodingKeys) -> String? {
        units[series.rawValue]
    }

    // The source writes micrograms with the Greek mu (U+03BC); the micro sign (U+00B5), which looks
    // the same, is the same unit, so a change between the two loses nothing.
    /// The spellings of the unit each series comes in: micrograms per cubic meter for the
    /// pollutants, the index itself for the US AQI, and grains per cubic meter for the pollen.
    static let expected: [AirQualitySeries.CodingKeys: Set<String>] = [
        .pm25: micrograms,
        .pm10: micrograms,
        .ozone: micrograms,
        .nitrogenDioxide: micrograms,
        .usAirQualityIndex: ["USAQI"],
        .alderPollen: grains,
        .birchPollen: grains,
        .grassPollen: grains,
        .mugwortPollen: grains,
        .olivePollen: grains,
        .ragweedPollen: grains
    ]

    /// Micrograms per cubic meter, with the Greek mu and with the micro sign.
    private static let micrograms: Set<String> = ["\u{03BC}g/m³", "\u{00B5}g/m³"]
    /// Grains per cubic meter.
    private static let grains: Set<String> = ["grains/m³"]
}
