// A short list of what the literature ties to migraine and what people keep in Health: sleep, the
// heart and breathing at rest, activity, noise and daylight, the cycle, what they drink, their
// mood, and the symptoms that come with an attack or before it. Rejected: medications, which need
// a list of their own, and headaches, which are what the model predicts.
/// One kind of Health data the app may read as a prediction feature, each in a fixed unit.
///
/// The person allows or refuses each kind on its own in HealthKit's sheet. HealthKit never says
/// which they refused: a refused kind reads as no samples.
public enum HealthDataType: String, CaseIterable, Hashable, Sendable {
    /// Time asleep, in any stage; each sample's value is 1.
    case sleep
    /// Heart rate variability (SDNN), in milliseconds.
    case heartRateVariability
    /// Resting heart rate, in beats a minute.
    case restingHeartRate
    /// Respiratory rate, in breaths a minute.
    case respiratoryRate
    /// Blood oxygen saturation, in percent.
    case oxygenSaturation
    /// The Apple Watch's wrist temperature during sleep, in degrees Celsius.
    case wristTemperature
    /// Steps taken.
    case steps
    /// Exercise, in minutes.
    case exerciseTime
    /// The sound level around the person, in A-weighted decibels.
    case environmentalAudioExposure
    /// Time spent in daylight, in minutes.
    case timeInDaylight
    /// Menstrual flow: each sample's value is 1 for flow of any amount, and 0 for a record of none.
    case menstrualFlow
    /// Caffeine, in milligrams.
    case caffeine
    /// Alcoholic drinks.
    case alcoholicBeverages
    /// Water, in milliliters.
    case water
    /// How the person felt, as the State of Mind log's valence: -1 very unpleasant through 1 very
    /// pleasant.
    case stateOfMind
    /// Nausea the person noted; each sample's value is 1.
    case nausea
    /// Dizziness the person noted; each sample's value is 1.
    case dizziness
    /// Fatigue the person noted; each sample's value is 1.
    case fatigue
    /// A change in appetite the person noted; each sample's value is 1.
    case appetiteChanges
    /// A change in mood the person noted; each sample's value is 1.
    case moodChanges
}
