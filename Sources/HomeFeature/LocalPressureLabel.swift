import BarometerService
import Foundation
import PressureUnits

/// The words the home screen shows and speaks under the weather source's pressure for the phone
/// barometer's newest reading: the pressure where the person is, which is lower than sea level's
/// the higher they are; or, when the barometer gives none, why.
struct LocalPressureLabel: Equatable {
    /// The line the screen shows: "Here, by your phone's barometer: 24.91 inHg".
    let text: String
    /// The line for VoiceOver: "Here, by your phone's barometer, 24.91 inches of mercury".
    let accessibilityLabel: String

    /// The label for `reading` in `unit`, its numbers written for `locale`.
    ///
    /// - Parameters:
    ///   - reading: The barometer's reading to describe.
    ///   - unit: The unit the pressure is shown in.
    ///   - locale: The language and region the numbers are written for.
    init(_ reading: PressureReading, in unit: PressureUnit, locale: Locale) {
        let pressure = reading.pressure.formatted(.pressure(in: unit).locale(locale))
        text = "Here, by your phone's barometer: \(pressure.digits) \(pressure.symbol)"
        accessibilityLabel = "Here, by your phone's barometer, \(pressure.spoken)"
    }

    /// The label saying the phone barometer gives no reading, and why: `error`.
    ///
    /// - Parameter error: Why the barometer's readings ended.
    init(_ error: BarometerError) {
        text = switch error {
        case .notAuthorized: "Your phone's barometer reading isn't available: Motion access is off."
        case .unavailable: "Your phone's barometer reading isn't available: this device has no barometer."
        }
        accessibilityLabel = text
    }
}
