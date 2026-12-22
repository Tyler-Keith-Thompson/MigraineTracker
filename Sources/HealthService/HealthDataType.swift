// What the literature ties to migraine or to the person's state before one, and what people keep in
// Health: sleep and its stages, the heart and breathing at rest and during sleep, activity, noise,
// daylight and UV, the cycle, what they eat and drink, their mood and mindfulness, their vitals, and
// every symptom Health records. Rejected: medications, which need a sheet of their own, and
// headaches, which are what the model predicts: another app's headache in the hours before an hour
// may be the very attack its label marks.
/// One kind of Health data the app may read as a prediction feature, each in a fixed unit.
///
/// The person allows or refuses each kind on its own in HealthKit's sheet. HealthKit never says
/// which they refused: a refused kind reads as no samples. The sleep's stages share HealthKit's
/// sleep analysis, each reading a part of it.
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
    /// pleasant; each sample carries the groups of labels and associations the log holds
    /// (``HealthSample/stateOfMindGroups``).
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
    /// Time in bed, from the sleep records that say so; each sample's value is 1.
    case sleepInBed
    /// Time awake during sleep, from the sleep records that say so; each sample's value is 1.
    case sleepAwake
    /// Time in deep sleep; each sample's value is 1.
    case deepSleep
    /// Time in REM sleep; each sample's value is 1.
    case remSleep
    /// The Apple Watch's breathing disturbances during a night's sleep, a count each hour asleep.
    case sleepingBreathingDisturbances
    /// Lower back pain the person noted; each sample's value is 1.
    case lowerBackPain
    /// Chest tightness or pain the person noted; each sample's value is 1.
    case chestTightnessOrPain
    /// Hot flashes the person noted; each sample's value is 1.
    case hotFlashes
    /// Night sweats the person noted; each sample's value is 1.
    case nightSweats
    /// Chills the person noted; each sample's value is 1.
    case chills
    /// A fever the person noted; each sample's value is 1.
    case fever
    /// Abdominal cramps the person noted; each sample's value is 1.
    case abdominalCramps
    /// Bloating the person noted; each sample's value is 1.
    case bloating
    /// Constipation the person noted; each sample's value is 1.
    case constipation
    /// Diarrhea the person noted; each sample's value is 1.
    case diarrhea
    /// A change in sleep the person noted; each sample's value is 1.
    case sleepChanges
    /// A memory lapse the person noted; each sample's value is 1.
    case memoryLapse
    /// A runny nose the person noted; each sample's value is 1.
    case runnyNose
    /// Sinus congestion the person noted; each sample's value is 1.
    case sinusCongestion
    /// A sore throat the person noted; each sample's value is 1.
    case soreThroat
    /// Coughing the person noted; each sample's value is 1.
    case coughing
    /// Wheezing the person noted; each sample's value is 1.
    case wheezing
    /// Acne the person noted; each sample's value is 1.
    case acne
    /// Breast pain the person noted; each sample's value is 1.
    case breastPain
    /// Pelvic pain the person noted; each sample's value is 1.
    case pelvicPain
    /// A skipped heartbeat the person noted; each sample's value is 1.
    case skippedHeartbeat
    /// A rapid, pounding or fluttering heartbeat the person noted; each sample's value is 1.
    case rapidPoundingOrFlutteringHeartbeat
    /// Shortness of breath the person noted; each sample's value is 1.
    case shortnessOfBreath
    /// Vomiting the person noted; each sample's value is 1.
    case vomiting
    /// Heartburn the person noted; each sample's value is 1.
    case heartburn
    /// A loss of smell the person noted; each sample's value is 1.
    case lossOfSmell
    /// A loss of taste the person noted; each sample's value is 1.
    case lossOfTaste
    /// A generalized body ache the person noted; each sample's value is 1.
    case generalizedBodyAche
    /// Fainting the person noted; each sample's value is 1.
    case fainting
    /// Vaginal dryness the person noted; each sample's value is 1.
    case vaginalDryness
    /// Hair loss the person noted; each sample's value is 1.
    case hairLoss
    /// Dry skin the person noted; each sample's value is 1.
    case drySkin
    /// Bladder incontinence the person noted; each sample's value is 1.
    case bladderIncontinence
    /// An ovulation test's result: 1 for a luteinizing hormone surge, the test's positive, and 0
    /// for any other.
    case ovulationTestResult
    /// The cervical mucus's quality, from 1 dry through 2 sticky, 3 creamy and 4 watery to 5 egg
    /// white.
    case cervicalMucusQuality
    /// Spotting between periods; each sample's value is 1.
    case intermenstrualBleeding
    /// A time the person used a contraceptive, of any type; each sample's value is 1.
    case contraceptive
    /// A time the person was pregnant; each sample's value is 1.
    case pregnancy
    /// A time the person was lactating; each sample's value is 1.
    case lactation
    /// Sexual activity; each sample's value is 1.
    case sexualActivity
    /// Dietary energy, in kilocalories.
    case dietaryEnergy
    /// Dietary sugar, in grams.
    case dietarySugar
    /// Dietary sodium, in milligrams.
    case dietarySodium
    /// Dietary carbohydrates, in grams.
    case dietaryCarbohydrates
    /// Dietary protein, in grams.
    case dietaryProtein
    /// Dietary fat, in grams.
    case dietaryFat
    /// The systolic blood pressure, in millimeters of mercury.
    case bloodPressureSystolic
    /// The diastolic blood pressure, in millimeters of mercury.
    case bloodPressureDiastolic
    /// The blood glucose, in milligrams a deciliter.
    case bloodGlucose
    /// The body temperature, in degrees Celsius.
    case bodyTemperature
    /// The heart rate while walking, in beats a minute.
    case walkingHeartRateAverage
    /// The heart rate, in beats a minute: each hour's highest.
    case heartRate
    /// A high heart rate the Apple Watch noticed while the person seemed inactive; each sample's
    /// value is 1.
    case highHeartRateEvent
    /// The estimated VO2 max, in milliliters a kilogram a minute.
    case vo2Max
    /// The physical effort, in kilocalories a kilogram an hour.
    case physicalEffort
    /// Time standing, in minutes.
    case standTime
    /// The active energy burned, in kilocalories.
    case activeEnergy
    /// The body mass, in kilograms; the features read only how it changed, never the mass itself.
    case bodyMass
    /// Mindfulness: each session's minutes.
    case mindfulSession
    /// The sound level of the person's headphones, in A-weighted decibels.
    case headphoneAudioExposure
    /// The UV index the person was exposed to: each hour's highest.
    case uvExposure
}
