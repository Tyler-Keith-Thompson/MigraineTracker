import BarometerService
import Foundation

/// The words the home screen shows and speaks for a reading: its pressure in whole hectopascals
/// and the time it was taken.
struct PressureReadingLabel: Equatable {
    /// The pressure in whole hectopascals, digits only: "1013".
    let pressure: String
    /// The unit's symbol: "hPa".
    let unit: String
    /// When the reading was taken, as a short time: "Updated 3:42 PM".
    let updated: String
    /// The pressure and the time as one sentence for VoiceOver:
    /// "Air pressure 1013 hectopascals, updated 3:42 PM".
    let accessibilityLabel: String

    /// The label for `reading`, its time written for `locale`, `calendar` and `timeZone`.
    ///
    /// - Parameters:
    ///   - reading: The reading to describe.
    ///   - locale: The language and region the numbers and the time are written for.
    ///   - calendar: The calendar the time is read in.
    ///   - timeZone: The time zone the time is shown in.
    init(_ reading: PressureReading, locale: Locale, calendar: Calendar, timeZone: TimeZone) {
        // Rounded before it is formatted, so the rounding is Swift's (half away from zero) rather
        // than whatever the number formatter does with a double just under a half.
        let hectopascals = Measurement(
            value: reading.pressure.converted(to: .hectopascals).value.rounded(),
            unit: UnitPressure.hectopascals
        )
        let time = reading.timestamp.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
        )
        pressure = hectopascals.value.formatted(.wholeNumber.locale(locale))
        unit = hectopascals.unit.symbol
        updated = "Updated \(time)"
        let spokenPressure = hectopascals.formatted(
            .measurement(width: .wide, usage: .asProvided, numberFormatStyle: .wholeNumber).locale(locale)
        )
        accessibilityLabel = "Air pressure \(spokenPressure), updated \(time)"
    }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double> {
    // No grouping: "1013", not "1,013", which reads as a list of two numbers at this size.
    /// A whole number without grouping separators.
    fileprivate static var wholeNumber: Self {
        .number.grouping(.never).precision(.fractionLength(0))
    }
}
