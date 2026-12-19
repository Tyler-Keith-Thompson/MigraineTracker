/// Which of an hour's features a model weighs.
///
/// ``MigrainePredictor`` picks the set from how many migraines the person has logged:
/// ``pressure`` until ``MigrainePredictor/conditionFeaturesMigraines``, then
/// ``pressureAndConditions``.
public enum FeatureSet: String, CaseIterable, Hashable, Sendable, Codable {
    // The raw values are kept in the stored model: never rename them.
    /// The weather's and the barometer's pressure, each its level and its changes over 1, 3, 6, 12
    /// and 24 hours: twelve numbers.
    case pressure
    /// The pressure's twelve, then how each of the weather's other conditions changed over 3, 6, 12
    /// and 24 hours, the precipitation's hour and totals over those hours, each air quality value's
    /// level and change over 24 hours, the context beyond the weather (the time of day and week and
    /// the holidays, the daylight, the travel and the calendar's load), and the Health data the person
    /// shares (sleep, heart, breathing, activity, noise, daylight, cycle, drinks, mood and symptoms):
    /// a hundred and twelve numbers.
    case pressureAndConditions

    /// How many numbers an hour's features give in this set.
    var count: Int {
        switch self {
        case .pressure: FeatureVector.pressureCount
        case .pressureAndConditions:
            FeatureVector.pressureCount + FeatureVector.conditionsCount + FeatureVector.airQualityCount + FeatureVector.contextCount
                + FeatureVector.healthCount
        }
    }
}
