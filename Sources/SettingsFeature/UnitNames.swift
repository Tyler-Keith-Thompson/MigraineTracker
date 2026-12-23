import PressureUnits

// The names the settings screen's unit rows write, apart from SettingsView to keep its file short.
/// A unit the settings screen offers as a choice: its name, then its symbol.
protocol NamedUnit: Hashable {
    /// The unit's name, as its choice writes it before the symbol and VoiceOver says it.
    var name: String { get }
    /// The unit's symbol, as its choice writes it after the name.
    var symbol: String { get }
}

extension PressureUnit: NamedUnit {
    var symbol: String { dimension.symbol }

    /// The unit's name, as its row writes it before the symbol and VoiceOver says it.
    var name: String {
        switch self {
        case .inchesOfMercury: "Inches of mercury"
        case .hectopascals: "Hectopascals"
        }
    }
}

extension TemperatureUnit: NamedUnit {
    var symbol: String { dimension.symbol }

    /// The unit's name, as its row writes it before the symbol and VoiceOver says it.
    var name: String {
        switch self {
        case .fahrenheit: "Fahrenheit"
        case .celsius: "Celsius"
        }
    }
}
