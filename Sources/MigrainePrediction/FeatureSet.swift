/// Which of an hour's features a model weighs.
///
/// ``MigrainePredictor`` picks the set from how many migraines the person has logged:
/// ``pressure`` until ``MigrainePredictor/conditionFeaturesMigraines``, then
/// ``pressureAndConditions``.
public enum FeatureSet: String, CaseIterable, Hashable, Sendable, Codable {
    // The raw values are kept in the stored model: never rename them.
    /// The weather's and the barometer's pressure, each its level and its changes over 1, 3, 6, 12
    /// and 24 hours, then what follows the hour: the weather's pressure changes over the next 6, 12
    /// and 24 hours and its low of the next 24, and the temperature's and the humidity's changes
    /// over the next 6, 12 and 24 hours: twenty-two numbers.
    case pressure
    /// The pressure's twenty-two, then how each of the weather's other conditions changed over 3, 6, 12
    /// and 24 hours, the precipitation's hour and totals over those hours, each air quality value's
    /// level and change over 24 hours, the context beyond the weather (the time of day and week and
    /// the holidays, the daylight, the travel and the calendar's load), and the Health data the person
    /// shares (sleep and its detail, heart, breathing, activity, noise, daylight, UV, cycle, diet,
    /// drinks, mood and mindfulness, vitals, symptoms and the doses of the medications they share), and how
    /// much their watch moved: a hundred and eighty-eight numbers.
    case pressureAndConditions

    /// How many numbers an hour's features give in this set.
    var count: Int {
        switch self {
        case .pressure: FeatureVector.pressureCount + FeatureVector.forecastCount
        case .pressureAndConditions:
            FeatureVector.pressureCount + FeatureVector.forecastCount
                + FeatureVector.conditionsCount + FeatureVector.airQualityCount
                + FeatureVector.contextCount + FeatureVector.healthCount + FeatureVector.movementCount
        }
    }
}
