import Foundation

/// Writes a pressure in a ``PressureUnit``: converted, rounded half away from zero to the unit's
/// ``PressureUnit/fractionLength``, and written for a locale without grouping separators.
///
/// ```swift
/// let pressure = Measurement(value: 101.325, unit: UnitPressure.kilopascals)
/// let written = pressure.formatted(.pressure(in: .inchesOfMercury).locale(Locale(identifier: "en_US")))
/// // written.digits == "29.92", written.symbol == "inHg", written.spoken == "29.92 inches of mercury"
/// ```
public struct PressureFormatStyle: FormatStyle {
    /// The unit the pressure is written in.
    public let unit: PressureUnit
    /// The language and region the digits and the words are written for.
    public let locale: Locale

    /// A style writing pressure in `unit` for `locale`.
    ///
    /// - Parameters:
    ///   - unit: The unit the pressure is written in.
    ///   - locale: The language and region the digits and the words are written for.
    public init(unit: PressureUnit, locale: Locale = .autoupdatingCurrent) {
        self.unit = unit
        self.locale = locale
    }

    /// `value` written in ``unit`` for ``locale``.
    ///
    /// - Parameter value: A pressure in any unit.
    /// - Returns: Its digits, its unit's symbol and its words.
    public func format(_ value: Measurement<UnitPressure>) -> FormattedPressure {
        let rounded = unit.rounded(value)
        // No grouping: "1013", not "1,013", which reads as a list of two numbers at the size the
        // home screen shows it.
        let number = FloatingPointFormatStyle<Double>.number
            .grouping(.never)
            .precision(.fractionLength(unit.fractionLength))
            .locale(locale)
        return FormattedPressure(
            digits: rounded.value.formatted(number),
            symbol: rounded.unit.symbol,
            spoken: rounded.formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: number).locale(locale))
        )
    }

    /// The same style, writing for `locale`.
    ///
    /// - Parameter locale: The language and region to write for.
    /// - Returns: A style with the same unit and `locale`.
    public func locale(_ locale: Locale) -> Self {
        PressureFormatStyle(unit: unit, locale: locale)
    }
}

extension FormatStyle where Self == PressureFormatStyle {
    /// A style writing pressure in `unit`, for the current locale until ``PressureFormatStyle/locale(_:)`` sets another.
    ///
    /// - Parameter unit: The unit the pressure is written in.
    /// - Returns: The style.
    public static func pressure(in unit: PressureUnit) -> Self {
        PressureFormatStyle(unit: unit)
    }
}
