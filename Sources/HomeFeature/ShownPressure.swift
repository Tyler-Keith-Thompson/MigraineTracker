import BarometerService

/// The pressure the home screen shows as its main figure, and the barometer's beside it.
enum ShownPressure: Equatable, Sendable {
    /// The weather source's newest sea-level reading, with the barometer's newest reading where the
    /// person is, when it has given one.
    case weather(PressureReading, barometer: PressureReading?)
    /// The weather source's newest sea-level reading, with why the barometer gives no reading: the
    /// device has none, or the person turned motion access off.
    case weatherWithoutBarometer(PressureReading, BarometerError)
    /// The barometer's newest reading, shown until the weather source has given one.
    case barometer(PressureReading)

    /// This pressure once the barometer's readings have ended with `error`: the weather source's
    /// reading alone, or `nil` when there is none to show.
    ///
    /// - Parameter error: Why the barometer's readings ended.
    func barometerEnded(_ error: BarometerError) -> ShownPressure? {
        switch self {
        case .weather(let weather, barometer: _), .weatherWithoutBarometer(let weather, _):
            .weatherWithoutBarometer(weather, error)
        case .barometer:
            nil
        }
    }
}
