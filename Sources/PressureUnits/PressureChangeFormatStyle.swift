import Foundation

/// Writes a change in pressure in a ``PressureUnit``: converted, rounded half away from zero to the
/// unit's ``PressureUnit/changeFractionLength``, and signed, for a locale without grouping
/// separators.
///
/// ```swift
/// let change = Measurement(value: -2.44, unit: UnitPressure.hectopascals)
/// let written = change.formatted(.pressureChange(in: .hectopascals).locale(Locale(identifier: "en_US")))
/// // written.digits == "-2.4", written.symbol == "hPa", written.spoken == "-2.4 hectopascals"
/// ```
///
/// A rise takes a plus sign and a fall a minus sign; a change that rounds to zero takes neither.
public struct PressureChangeFormatStyle: FormatStyle {
    /// The unit the change is written in.
    public let unit: PressureUnit
    /// The language and region the digits and the words are written for.
    public let locale: Locale

    /// A style writing a change in pressure in `unit` for `locale`.
    ///
    /// - Parameters:
    ///   - unit: The unit the change is written in.
    ///   - locale: The language and region the digits and the words are written for.
    public init(unit: PressureUnit, locale: Locale = .autoupdatingCurrent) {
        self.unit = unit
        self.locale = locale
    }

    /// `value` written in ``unit`` for ``locale``, with its sign.
    ///
    /// - Parameter value: A change in pressure in any unit.
    /// - Returns: Its signed digits, its unit's symbol and its words.
    public func format(_ value: Measurement<UnitPressure>) -> FormattedPressure {
        let rounded = unit.roundedChange(value)
        let number = FloatingPointFormatStyle<Double>.number
            .grouping(.never)
            .precision(.fractionLength(unit.changeFractionLength))
            .sign(strategy: .always(includingZero: false))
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
        PressureChangeFormatStyle(unit: unit, locale: locale)
    }
}

extension FormatStyle where Self == PressureChangeFormatStyle {
    /// A style writing a change in pressure in `unit`, for the current locale until
    /// ``PressureChangeFormatStyle/locale(_:)`` sets another.
    ///
    /// - Parameter unit: The unit the change is written in.
    /// - Returns: The style.
    public static func pressureChange(in unit: PressureUnit) -> Self {
        PressureChangeFormatStyle(unit: unit)
    }
}
