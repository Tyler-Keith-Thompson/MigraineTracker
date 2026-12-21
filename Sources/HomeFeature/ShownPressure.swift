import BarometerService

/// The pressure the home screen shows as its main figure, and the barometer's beside it.
enum ShownPressure: Equatable, Sendable {
    /// The weather source's newest sea-level reading, with the barometer's newest reading where the
    /// person is, when it has given one.
    case weather(PressureReading, barometer: PressureReading?)
    /// The weather source's newest sea-level reading, while the person has turned motion access off,
    /// so the barometer gives no reading.
    case weatherWithMotionAccessOff(PressureReading)
    /// The barometer's newest reading, shown until the weather source has given one.
    case barometer(PressureReading)

    /// The weather source's reading shown, or `nil` while the barometer's shows alone.
    var weather: PressureReading? {
        switch self {
        case .weather(let weather, barometer: _), .weatherWithMotionAccessOff(let weather): weather
        case .barometer: nil
        }
    }

    // A device with no barometer (an iPad) says nothing of it: there is nothing the person can do,
    // and the weather's figure is the screen's whole answer there. Motion access the person can turn
    // back on, so that says why.
    // `unavailable` also covers a Core Motion failure on an iPhone that has a barometer (_Altimeter
    // maps every error but refused access to it), so there the barometer's line goes without a word.
    // Accepted: the failure is rare and logged, the person can do nothing about it, and the line it
    // replaced said "this device has no barometer", which was wrong there too.
    /// This pressure once the barometer's readings have ended with `error`: the weather source's
    /// reading alone, saying so when motion access is off, or `nil` when there is none to show.
    ///
    /// - Parameter error: Why the barometer's readings ended.
    func barometerEnded(_ error: BarometerError) -> ShownPressure? {
        switch (self, error) {
        case (.weather(let weather, barometer: _), .unavailable), (.weatherWithMotionAccessOff(let weather), .unavailable):
            .weather(weather, barometer: nil)
        case (.weather(let weather, barometer: _), .notAuthorized), (.weatherWithMotionAccessOff(let weather), .notAuthorized):
            .weatherWithMotionAccessOff(weather)
        case (.barometer, _):
            nil
        }
    }
}
