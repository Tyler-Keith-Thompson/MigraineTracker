import PressureUnits
import UsageAnalytics

// The events name units in words of their own, which the tracking plan fixes: these translate the
// app's units to them, here where both are imported.
extension PressureUnitPicked.Unit {
    /// The event's name for `unit`.
    init(_ unit: PressureUnit) {
        switch unit {
        case .inchesOfMercury: self = .inchesOfMercury
        case .hectopascals: self = .hectopascals
        }
    }
}

extension TemperatureUnitPicked.Unit {
    /// The event's name for `unit`.
    init(_ unit: TemperatureUnit) {
        switch unit {
        case .fahrenheit: self = .fahrenheit
        case .celsius: self = .celsius
        }
    }
}
