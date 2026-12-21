/// A way a part of the weather went that the summary of the latest episodes can say they shared: the
/// pressure fell, the temperature fell or the humidity rose.
public enum WeatherChange: CaseIterable, Hashable, Sendable {
    /// The pressure fell.
    case pressureFell
    /// The temperature fell.
    case temperatureFell
    /// The humidity rose.
    case humidityRose

    /// The part of the weather that went this way.
    public var quantity: WeatherQuantity {
        switch self {
        case .pressureFell: .pressure
        case .temperatureFell: .temperature
        case .humidityRose: .humidity
        }
    }

    /// Whether the change goes down, so its lowest is its largest.
    var isFall: Bool {
        self != .humidityRose
    }

    /// Whether a signed `size` goes this way by `threshold` or more.
    func reaches(_ size: Double, _ threshold: Double) -> Bool {
        isFall ? size <= -threshold : size >= threshold
    }

    /// Whether a signed `size` goes this way by the quantity's smallest notable change or more.
    func isNotable(_ size: Double) -> Bool {
        reaches(size, quantity.smallestNotableChange)
    }
}
