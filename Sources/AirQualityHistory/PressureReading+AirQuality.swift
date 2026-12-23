import BarometerService
import Foundation

// Here rather than in WeatherHistory, whose forecast these readings come from: this module already
// knows both types, and the weather's knows nothing of the air.
extension Sequence<PressureReading> {
    /// These readings in the same order, each of the weather source's forecast
    /// (``/BarometerService/PressureSource/forecast``) carrying the air `airQuality` gives its GMT
    /// hour.
    ///
    /// A forecast reading of an hour `airQuality` holds nothing for, and a reading of any other
    /// source, comes back as it was. Of two of `airQuality`'s readings for one hour, the first
    /// counts. An hour `airQuality` holds and these readings don't is left out, as a reading needs a
    /// pressure.
    ///
    /// ```swift
    /// let forecast = try await weatherForecast.hourlyForecast(at: place, from: now).execute()
    /// let air = try await airQualityForecast.hourlyAirQualityForecast(at: place, from: now).execute()
    /// let readings = forecast.readings.carrying(airQuality: air)
    /// ```
    ///
    /// - Parameter airQuality: The air at each hour, in any order, each at the start of its hour.
    /// - Returns: The readings, each forecast reading of an hour `airQuality` holds carrying that
    ///   hour's air.
    /// - Complexity: O(*n* + *m*) for *n* readings and *m* hours of air.
    public func carrying(airQuality: some Sequence<AirQualityReading>) -> [PressureReading] {
        let byHour = airQuality.reduce(into: [Int: AirQuality]()) { byHour, reading in
            if byHour[reading.timestamp.gmtHour] == nil {
                byHour[reading.timestamp.gmtHour] = reading.airQuality
            }
        }
        return map { reading in
            guard reading.source == .forecast, let air = byHour[reading.timestamp.gmtHour] else {
                return reading
            }
            return PressureReading(
                pressure: reading.pressure,
                timestamp: reading.timestamp,
                source: reading.source,
                location: reading.location,
                conditions: reading.conditions,
                airQuality: air,
                elevation: reading.elevation,
                retrievedAt: reading.retrievedAt,
                deviceFamily: reading.deviceFamily
            )
        }
    }
}

extension Date {
    // Written again rather than shared with HistoryBackfill, which counts hours alike: the two
    // modules know nothing of each other, and the line is one.
    /// The number of whole GMT hours since the Unix epoch at the start of the hour this falls in.
    fileprivate var gmtHour: Int {
        Int((timeIntervalSince1970 / 3_600).rounded(.down))
    }
}
