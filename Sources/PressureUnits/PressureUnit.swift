import Foundation

/// A unit the app shows pressure in.
///
/// US weather reports give pressure in inches of mercury, so that is the unit a person sees until
/// they pick another.
public enum PressureUnit: String, CaseIterable, Codable, Hashable, Sendable {
    /// Inches of mercury, written to two decimal places: "29.92 inHg".
    case inchesOfMercury
    /// Hectopascals, written as a whole number: "1013 hPa".
    case hectopascals

    /// Foundation's unit for this one, which converts to and from every other unit of pressure.
    public var dimension: UnitPressure {
        switch self {
        case .inchesOfMercury: .inchesOfMercury
        case .hectopascals: .hectopascals
        }
    }

    /// How many digits a pressure in this unit has after the decimal point: 2 for inches of
    /// mercury, 0 for hectopascals.
    public var fractionLength: Int {
        switch self {
        case .inchesOfMercury: 2
        case .hectopascals: 0
        }
    }

    /// `pressure` converted to this unit and rounded to its ``fractionLength``, half away from zero.
    ///
    /// A pressure that isn't finite, or is beyond Decimal's range, is converted but not rounded.
    ///
    /// - Parameter pressure: A pressure in any unit.
    /// - Returns: The pressure in this unit, rounded: 101.325 kPa is 29.92 inHg or 1013 hPa.
    public func rounded(_ pressure: Measurement<UnitPressure>) -> Measurement<UnitPressure> {
        let converted = pressure.converted(to: dimension)
        return Measurement(value: converted.value.rounded(toPlaces: fractionLength), unit: dimension)
    }
}

extension Double {
    // Rounded in decimal, from the shortest decimal that reads back as this double, so a value
    // written 1.005 rounds to 1.01 as it reads, rather than to 1.00 as its binary value (just
    // under 1.005) would when scaled by 100 and rounded.
    /// This value rounded to `places` decimal places, half away from zero, or itself when it isn't
    /// finite or is beyond Decimal's range.
    fileprivate func rounded(toPlaces places: Int) -> Double {
        guard var exact = Decimal(string: description, locale: Locale(identifier: "en_US_POSIX")) else {
            return self
        }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &exact, places, .plain)
        // Read back from its digits, which gives the double nearest the decimal; converting
        // through NSNumber can land a bit off (29.92 would become 29.919999999999998). The digits
        // of a finite decimal always read as a double, so the fallback never runs.
        return Double(rounded.description) ?? self
    }
}
