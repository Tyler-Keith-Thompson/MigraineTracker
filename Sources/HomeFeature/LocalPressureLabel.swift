import BarometerService
import Foundation
import PressureUnits

/// The words the home screen shows and speaks under the weather source's pressure for the device's
/// barometer's newest reading: the pressure where the person is, which is lower than sea level's
/// the higher they are; or, while motion access is off, that it gives none.
struct LocalPressureLabel: Equatable {
    /// The line the screen shows: "Here, by your phone's barometer: 24.91 inHg", or on an iPad "Here,
    /// by your iPad's barometer: 24.91 inHg".
    let text: String
    /// The line for VoiceOver: "Here, by your phone's barometer, 24.91 inches of mercury".
    let accessibilityLabel: String

    /// The label for `reading` in `unit`, its numbers written for `locale`.
    ///
    /// - Parameters:
    ///   - reading: The barometer's reading to describe.
    ///   - unit: The unit the pressure is shown in.
    ///   - locale: The language and region the numbers are written for.
    ///   - deviceName: What the words call this device, "iPhone" or "iPad", whose barometer they name.
    init(_ reading: PressureReading, in unit: PressureUnit, locale: Locale, deviceName: String) {
        let pressure = reading.pressure.formatted(.pressure(in: unit).locale(locale))
        let device = deviceName.barometerOwner
        text = "Here, by your \(device)'s barometer: \(pressure.digits) \(pressure.symbol)"
        accessibilityLabel = "Here, by your \(device)'s barometer, \(pressure.spoken)"
    }

    /// The label saying the device's barometer gives no reading because motion access is off:
    /// "Your phone's barometer reading isn't available: Motion access is off.", or "Your iPad's" on
    /// an iPad.
    ///
    /// - Parameter deviceName: What the words call this device, "iPhone" or "iPad".
    /// - Returns: The label, the same words shown and spoken.
    static func motionAccessOff(deviceName: String) -> LocalPressureLabel {
        let line = "Your \(deviceName.barometerOwner)'s barometer reading isn't available: Motion access is off."
        return LocalPressureLabel(text: line, accessibilityLabel: line)
    }

    private init(text: String, accessibilityLabel: String) {
        self.text = text
        self.accessibilityLabel = accessibilityLabel
    }
}

extension String {
    // An iPhone keeps "phone", as people say it; any other device is named.
    /// The device whose barometer the words name, as in "your phone's barometer" or "your iPad's
    /// barometer", for this device name.
    fileprivate var barometerOwner: String {
        self == "iPhone" ? "phone" : self
    }
}
