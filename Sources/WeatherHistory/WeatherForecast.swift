import BarometerService

/// The weather source's forecast at a place: one reading for each hour from the one it was asked
/// from that it gives a sea-level pressure for.
public struct WeatherForecast: Sendable, Hashable {
    /// The forecast hours, oldest first, each a reading whose source is
    /// ``/BarometerService/PressureSource/forecast``, carrying the hour's forecast
    /// ``/BarometerService/PressureReading/conditions`` and the ground's height at the place.
    public let readings: [PressureReading]

    /// A forecast of `readings`.
    ///
    /// - Parameter readings: The forecast hours, oldest first.
    public init(readings: [PressureReading]) {
        self.readings = readings
    }
}
