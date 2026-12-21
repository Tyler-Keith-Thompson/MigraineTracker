import PressureUnits

// The names the settings screen's unit rows write, apart from SettingsView to keep its file short.
extension PressureUnit {
    /// The unit's name, as its row writes it before the symbol and VoiceOver says it.
    var name: String {
        switch self {
        case .inchesOfMercury: "Inches of mercury"
        case .hectopascals: "Hectopascals"
        }
    }
}

extension TemperatureUnit {
    /// The unit's name, as its row writes it before the symbol and VoiceOver says it.
    var name: String {
        switch self {
        case .fahrenheit: "Fahrenheit"
        case .celsius: "Celsius"
        }
    }
}
