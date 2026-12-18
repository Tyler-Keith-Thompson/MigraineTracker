import Foundation

/// A unit the app shows temperature in.
///
/// Until the person picks one, a temperature shows in the unit of their region: Fahrenheit where
/// the region measures in US units, Celsius everywhere else.
public enum TemperatureUnit: String, CaseIterable, Codable, Hashable, Sendable {
    /// Degrees Fahrenheit, written as a whole number: "68°F".
    case fahrenheit
    /// Degrees Celsius, written as a whole number: "20°C".
    case celsius

    // The measurement system rather than the region code: it follows a region whose code the app
    // doesn't list (Liberia's, say) and a person's own choice of measurement system in Settings.
    // The UK measures temperature in Celsius though it keeps miles, so only US units mean
    // Fahrenheit.
    /// The unit people in `region` read temperatures in: ``fahrenheit`` where its measurement
    /// system is the US one, ``celsius`` otherwise.
    ///
    /// - Parameter region: The locale whose measurement system decides.
    public init(region: Locale) {
        self = region.measurementSystem == .us ? .fahrenheit : .celsius
    }

    /// Foundation's unit for this one, which converts to and from every other unit of temperature.
    public var dimension: UnitTemperature {
        switch self {
        case .fahrenheit: .fahrenheit
        case .celsius: .celsius
        }
    }
}
