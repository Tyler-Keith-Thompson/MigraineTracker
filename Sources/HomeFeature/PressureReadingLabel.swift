import BarometerService
import Foundation
import PressureUnits

/// The words the home screen shows and speaks for its main reading: its pressure in the person's
/// unit, where it came from when that is the phone's barometer, and the time it was taken.
struct PressureReadingLabel: Equatable {
    /// The pressure's digits, rounded for its unit: "29.92", "1013".
    let pressure: String
    /// The unit's symbol: "inHg", "hPa".
    let unit: String
    /// Where the reading came from, for a reading from the phone's barometer: "From your phone's
    /// barometer". `nil` for the weather source's, which is the figure the screen shows by default.
    let source: String?
    /// When the reading was taken, as a short time: "Updated 3:42 PM".
    let updated: String
    /// The pressure, its source and the time as one sentence for VoiceOver:
    /// "Air pressure 29.92 inches of mercury, updated 3:42 PM".
    let accessibilityLabel: String

    /// The label for `reading` in `unit`, its numbers and time written for `locale`, `calendar` and
    /// `timeZone`.
    ///
    /// - Parameters:
    ///   - reading: The reading to describe.
    ///   - unit: The unit the pressure is shown in.
    ///   - locale: The language and region the numbers and the time are written for.
    ///   - calendar: The calendar the time is read in.
    ///   - timeZone: The time zone the time is shown in.
    init(_ reading: PressureReading, in unit: PressureUnit, locale: Locale, calendar: Calendar, timeZone: TimeZone) {
        let pressure = reading.pressure.formatted(.pressure(in: unit).locale(locale))
        let time = reading.timestamp.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
        )
        self.pressure = pressure.digits
        self.unit = pressure.symbol
        source = reading.source == .barometer ? "From your phone's barometer" : nil
        updated = "Updated \(time)"
        accessibilityLabel = if reading.source == .barometer {
            "Air pressure \(pressure.spoken), from your phone's barometer, updated \(time)"
        } else {
            "Air pressure \(pressure.spoken), updated \(time)"
        }
    }
}
