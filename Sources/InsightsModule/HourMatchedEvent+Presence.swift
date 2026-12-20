import TrainingSetModule

extension HourMatchedEvent {
    // The three together have no answer only while none of them says no: one known to have gone the
    // other way already rules the event out.
    /// Whether the event stood at the hour `features` are of, or `nil` when they don't say.
    ///
    /// - Parameters:
    ///   - features: The hour's features.
    ///   - tenthPercentile: The person's tenth percentile of the weather's pressure, in hectopascals,
    ///     or `nil` when the history is too short to say; the low has no answer without it.
    func isPresent(in features: TrainingExample.Features, tenthPercentile: Double?) -> Bool? {
        switch self {
        case .pressureLow:
            return tenthPercentile.map { features.weather.level <= $0 }
        case .pressureFellAsAirCooledAndDampened:
            let parts = [
                features.weather.sixHourChange.map { $0 <= -1.5 },
                features.conditions.temperature?.sixHourChange.map { $0 <= -3 },
                features.conditions.relativeHumidity?.sixHourChange.map { $0 >= 10 }
            ]
            if parts.contains(false) {
                return false
            }
            return parts.contains(nil) ? nil : true
        default:
            guard let size = size(in: features), let threshold else { return nil }
            return isFall ? size <= -threshold : size >= threshold
        }
    }

    /// The event's measure at the hour `features` are of: the change it reads, signed, or the
    /// pressure itself for the low; `nil` for the three together, and when the features don't say.
    func size(in features: TrainingExample.Features) -> Double? {
        switch self {
        case .pressureFellOverTwelveHours: features.weather.twelveHourChange
        case .pressureLow: features.weather.level
        case .temperatureDroppedOverThreeHours: features.conditions.temperature?.threeHourChange
        case .temperatureDroppedOverSixHours: features.conditions.temperature?.sixHourChange
        case .humidityRoseOverThreeHours: features.conditions.relativeHumidity?.threeHourChange
        case .humidityRoseOverSixHours: features.conditions.relativeHumidity?.sixHourChange
        case .pressureFellAsAirCooledAndDampened: nil
        }
    }

    /// Whether the event's measure goes down when it comes, so its lowest is its largest.
    var isFall: Bool {
        switch self {
        case .humidityRoseOverThreeHours, .humidityRoseOverSixHours: false
        default: true
        }
    }
}
