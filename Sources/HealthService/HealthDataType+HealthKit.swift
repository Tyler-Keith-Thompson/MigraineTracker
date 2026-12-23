import Foundation

// What the store asks HealthKit for each kind of the prediction's data and how it reads the answer
// back, apart from _HealthStore so each file keeps to one job. The package functions here are
// checked in the simulator without the store, as the test host has no HealthKit entitlement.
#if canImport(HealthKit) && os(iOS)
import HealthKit

extension NSPredicate {
    /// The samples that overlap `interval`: any that ended at its start or later and started before
    /// its end.
    ///
    /// - Parameter interval: The span of time to read.
    /// - Returns: The predicate a read of the prediction's data matches samples with.
    package static func samples(overlapping interval: DateInterval) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: [])
    }
}

/// How a kind of Health data is read.
enum HealthReading {
    /// Hourly statistics of a quantity, in `unit`: its sum, its mean or its highest, as `options`
    /// say.
    case quantity(HKQuantityTypeIdentifier, unit: HKUnit, options: HKStatisticsOptions)
    /// Each record of a category.
    case category(HKCategoryTypeIdentifier)
    /// Each State of Mind log.
    case stateOfMind
}

extension HealthDataType {
    /// The type HealthKit keeps this kind of data as.
    package var objectType: HKObjectType {
        switch reading {
        case .quantity(let identifier, _, _): HKQuantityType(identifier)
        case .category(let identifier): HKCategoryType(identifier)
        case .stateOfMind: HKObjectType.stateOfMindType()
        }
    }

    // Summed where a day's amount is what matters, averaged where the level is, and the highest
    // where a peak is: the heart rate's (a mean an hour hides a spike) and the UV index's.
    /// How the store reads this kind.
    var reading: HealthReading {
        if let quantity { return quantity }
        switch self {
        case .sleep, .sleepInBed, .sleepAwake, .deepSleep, .remSleep: return .category(.sleepAnalysis)
        case .stateOfMind: return .stateOfMind
        default: return .category(categoryIdentifier)
        }
    }

    /// How the store reads this kind when it is a quantity, or `nil` for one that isn't.
    private var quantity: HealthReading? {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        switch self {
        case .heartRateVariability: return .quantity(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), options: .discreteAverage)
        case .restingHeartRate: return .quantity(.restingHeartRate, unit: perMinute, options: .discreteAverage)
        case .respiratoryRate: return .quantity(.respiratoryRate, unit: perMinute, options: .discreteAverage)
        case .oxygenSaturation: return .quantity(.oxygenSaturation, unit: .percent(), options: .discreteAverage)
        case .wristTemperature: return .quantity(.appleSleepingWristTemperature, unit: .degreeCelsius(), options: .discreteAverage)
        case .steps: return .quantity(.stepCount, unit: .count(), options: .cumulativeSum)
        case .exerciseTime: return .quantity(.appleExerciseTime, unit: .minute(), options: .cumulativeSum)
        case .environmentalAudioExposure:
            return .quantity(.environmentalAudioExposure, unit: .decibelAWeightedSoundPressureLevel(), options: .discreteAverage)
        case .timeInDaylight: return .quantity(.timeInDaylight, unit: .minute(), options: .cumulativeSum)
        case .caffeine: return .quantity(.dietaryCaffeine, unit: .gramUnit(with: .milli), options: .cumulativeSum)
        case .alcoholicBeverages: return .quantity(.numberOfAlcoholicBeverages, unit: .count(), options: .cumulativeSum)
        case .water: return .quantity(.dietaryWater, unit: .literUnit(with: .milli), options: .cumulativeSum)
        case .sleepingBreathingDisturbances: return .quantity(.appleSleepingBreathingDisturbances, unit: .count(), options: .discreteAverage)
        case .dietaryEnergy: return .quantity(.dietaryEnergyConsumed, unit: .kilocalorie(), options: .cumulativeSum)
        case .dietarySugar: return .quantity(.dietarySugar, unit: .gram(), options: .cumulativeSum)
        case .dietarySodium: return .quantity(.dietarySodium, unit: .gramUnit(with: .milli), options: .cumulativeSum)
        case .dietaryCarbohydrates: return .quantity(.dietaryCarbohydrates, unit: .gram(), options: .cumulativeSum)
        case .dietaryProtein: return .quantity(.dietaryProtein, unit: .gram(), options: .cumulativeSum)
        case .dietaryFat: return .quantity(.dietaryFatTotal, unit: .gram(), options: .cumulativeSum)
        case .bloodPressureSystolic: return .quantity(.bloodPressureSystolic, unit: .millimeterOfMercury(), options: .discreteAverage)
        case .bloodPressureDiastolic: return .quantity(.bloodPressureDiastolic, unit: .millimeterOfMercury(), options: .discreteAverage)
        case .bloodGlucose:
            return .quantity(.bloodGlucose, unit: .gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci)), options: .discreteAverage)
        case .bodyTemperature: return .quantity(.bodyTemperature, unit: .degreeCelsius(), options: .discreteAverage)
        case .walkingHeartRateAverage: return .quantity(.walkingHeartRateAverage, unit: perMinute, options: .discreteAverage)
        case .heartRate: return .quantity(.heartRate, unit: perMinute, options: .discreteMax)
        case .vo2Max:
            let unit = HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
            return .quantity(.vo2Max, unit: unit, options: .discreteAverage)
        case .physicalEffort:
            let unit = HKUnit.kilocalorie().unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .hour()))
            return .quantity(.physicalEffort, unit: unit, options: .discreteAverage)
        case .standTime: return .quantity(.appleStandTime, unit: .minute(), options: .cumulativeSum)
        case .activeEnergy: return .quantity(.activeEnergyBurned, unit: .kilocalorie(), options: .cumulativeSum)
        case .bodyMass: return .quantity(.bodyMass, unit: .gramUnit(with: .kilo), options: .discreteAverage)
        case .headphoneAudioExposure:
            return .quantity(.headphoneAudioExposure, unit: .decibelAWeightedSoundPressureLevel(), options: .discreteAverage)
        case .uvExposure: return .quantity(.uvExposure, unit: .count(), options: .discreteMax)
        default: return nil
        }
    }

    // Reached only for the kinds `reading` sends here: every category but the sleep's stages, read
    // from the sleep analysis; the last of them, the mindful session, is the default.
    /// The category HealthKit keeps this kind as.
    private var categoryIdentifier: HKCategoryTypeIdentifier {
        switch self {
        case .menstrualFlow: .menstrualFlow
        case .nausea: .nausea
        case .dizziness: .dizziness
        case .fatigue: .fatigue
        case .appetiteChanges: .appetiteChanges
        case .moodChanges: .moodChanges
        case .lowerBackPain: .lowerBackPain
        case .chestTightnessOrPain: .chestTightnessOrPain
        case .hotFlashes: .hotFlashes
        case .nightSweats: .nightSweats
        case .chills: .chills
        case .fever: .fever
        case .abdominalCramps: .abdominalCramps
        case .bloating: .bloating
        case .constipation: .constipation
        case .diarrhea: .diarrhea
        case .sleepChanges: .sleepChanges
        case .memoryLapse: .memoryLapse
        case .runnyNose: .runnyNose
        case .sinusCongestion: .sinusCongestion
        case .soreThroat: .soreThroat
        case .coughing: .coughing
        case .wheezing: .wheezing
        case .acne: .acne
        case .breastPain: .breastPain
        case .pelvicPain: .pelvicPain
        case .skippedHeartbeat: .skippedHeartbeat
        case .rapidPoundingOrFlutteringHeartbeat: .rapidPoundingOrFlutteringHeartbeat
        case .shortnessOfBreath: .shortnessOfBreath
        case .vomiting: .vomiting
        case .heartburn: .heartburn
        case .lossOfSmell: .lossOfSmell
        case .lossOfTaste: .lossOfTaste
        case .generalizedBodyAche: .generalizedBodyAche
        case .fainting: .fainting
        case .vaginalDryness: .vaginalDryness
        case .hairLoss: .hairLoss
        case .drySkin: .drySkin
        case .bladderIncontinence: .bladderIncontinence
        case .ovulationTestResult: .ovulationTestResult
        case .cervicalMucusQuality: .cervicalMucusQuality
        case .intermenstrualBleeding: .intermenstrualBleeding
        case .contraceptive: .contraceptive
        case .pregnancy: .pregnancy
        case .lactation: .lactation
        case .sexualActivity: .sexualActivity
        case .highHeartRateEvent: .highHeartRateEvent
        default: .mindfulSession
        }
    }

    /// The symptoms recorded with a severity, which a record of "not present" says the person
    /// didn't have.
    fileprivate static let severitySymptoms: Set<HealthDataType> = [
        .nausea, .dizziness, .fatigue, .lowerBackPain, .chestTightnessOrPain, .hotFlashes, .nightSweats, .chills, .fever,
        .abdominalCramps, .bloating, .constipation, .diarrhea, .memoryLapse, .runnyNose, .sinusCongestion, .soreThroat,
        .coughing, .wheezing, .acne, .breastPain, .pelvicPain, .skippedHeartbeat, .rapidPoundingOrFlutteringHeartbeat,
        .shortnessOfBreath, .vomiting, .heartburn, .lossOfSmell, .lossOfTaste, .generalizedBodyAche, .fainting,
        .vaginalDryness, .hairLoss, .drySkin, .bladderIncontinence
    ]

    /// The records that only say something happened, each a sample of 1.
    fileprivate static let occurrences: Set<HealthDataType> = [
        .intermenstrualBleeding, .contraceptive, .pregnancy, .lactation, .sexualActivity, .highHeartRateEvent
    ]

    /// The sleep stages each sleep kind reads.
    fileprivate var sleepStages: Set<HKCategoryValueSleepAnalysis> {
        switch self {
        case .sleep: HKCategoryValueSleepAnalysis.allAsleepValues
        case .sleepInBed: [.inBed]
        case .sleepAwake: [.awake]
        case .deepSleep: [.asleepDeep]
        case .remSleep: [.asleepREM]
        default: []
        }
    }
}

extension HealthSample {
    /// The hour HealthKit's `statistics` sum up, in `unit`, its sum, mean or highest as `options`
    /// say, or `nil` when it has none; oxygen saturation in percent rather than HealthKit's
    /// fraction.
    init?(_ statistics: HKStatistics, of type: HealthDataType, unit: HKUnit, options: HKStatisticsOptions) {
        let quantity = if options.contains(.cumulativeSum) {
            statistics.sumQuantity()
        } else if options.contains(.discreteMax) {
            statistics.maximumQuantity()
        } else {
            statistics.averageQuantity()
        }
        guard let quantity else { return nil }
        let scale: Double = type == .oxygenSaturation ? 100 : 1
        self.init(start: statistics.startDate, end: statistics.endDate, value: quantity.doubleValue(for: unit) * scale)
    }

    /// The sample HealthKit's category `sample` of `type` records, or `nil` for a record that says
    /// the person had none (a symptom not present, no change in appetite), a sleep stage the kind
    /// doesn't read, or a value no SDK this app knows gives.
    ///
    /// - Parameters:
    ///   - sample: The record HealthKit gave back.
    ///   - type: The kind of data it was read as.
    package init?(_ sample: HKCategorySample, of type: HealthDataType) {
        guard let value = Self.value(of: sample, as: type) else { return nil }
        self.init(start: sample.startDate, end: sample.endDate, value: value)
    }

    /// The value `sample` gives as `type`, or `nil` when it gives none.
    private static func value(of sample: HKCategorySample, as type: HealthDataType) -> Double? {
        if HealthDataType.severitySymptoms.contains(type) {
            return sample.value == HKCategoryValueSeverity.notPresent.rawValue ? nil : 1
        }
        if HealthDataType.occurrences.contains(type) {
            return 1
        }
        switch type {
        case .sleep, .sleepInBed, .sleepAwake, .deepSleep, .remSleep:
            guard let stage = HKCategoryValueSleepAnalysis(rawValue: sample.value), type.sleepStages.contains(stage) else { return nil }
            return 1
        case .menstrualFlow, .ovulationTestResult, .cervicalMucusQuality:
            return cycleValue(of: sample, as: type)
        case .appetiteChanges:
            return sample.value == HKCategoryValueAppetiteChanges.noChange.rawValue ? nil : 1
        case .moodChanges, .sleepChanges:
            return sample.value == HKCategoryValuePresence.notPresent.rawValue ? nil : 1
        case .mindfulSession:
            return sample.endDate.timeIntervalSince(sample.startDate) / 60
        default:
            // Not categories: the store never reads them as one.
            return nil
        }
    }

    /// The value a record of the cycle, `sample`, gives as `type`: a flow 1 and none 0, an
    /// ovulation test 1 for a surge of luteinizing hormone and 0 for any other result, the mucus's
    /// quality from 1 (dry) to 5 (egg white); `nil` for a value no SDK this app knows gives.
    private static func cycleValue(of sample: HKCategorySample, as type: HealthDataType) -> Double? {
        switch type {
        case .menstrualFlow:
            return sample.value == HKCategoryValueVaginalBleeding.none.rawValue ? 0 : 1
        case .ovulationTestResult:
            guard HKCategoryValueOvulationTestResult(rawValue: sample.value) != nil else { return nil }
            return sample.value == HKCategoryValueOvulationTestResult.luteinizingHormoneSurge.rawValue ? 1 : 0
        default:
            guard HKCategoryValueCervicalMucusQuality(rawValue: sample.value) != nil else { return nil }
            return Double(sample.value)
        }
    }

    /// The sample HealthKit's State of Mind log `sample` records: its valence, carrying the groups
    /// of labels and associations the log holds.
    ///
    /// - Parameter sample: The log HealthKit gave back.
    package init(_ sample: HKStateOfMind) {
        let groups = StateOfMindGroup.allCases.filter { $0.isCarried(by: sample) }
        self.init(start: sample.startDate, end: sample.endDate, value: sample.valence, stateOfMindGroups: Set(groups))
    }
}

extension StateOfMindGroup {
    /// Whether HealthKit's State of Mind log `sample` carries a label or an association of this
    /// group.
    fileprivate func isCarried(by sample: HKStateOfMind) -> Bool {
        switch self {
        case .tense: sample.labels.contains(where: [.stressed, .anxious, .worried, .overwhelmed, .scared].contains)
        case .irritable: sample.labels.contains(where: [.angry, .annoyed, .irritated, .frustrated].contains)
        case .low: sample.labels.contains(where: [.sad, .drained, .discouraged, .hopeless, .lonely, .disappointed].contains)
        case .relaxed: sample.labels.contains(where: [.calm, .peaceful, .relieved, .content].contains)
        case .aboutWork: sample.associations.contains(where: [.work, .tasks, .money, .education].contains)
        case .aboutHealth: sample.associations.contains(.health)
        }
    }
}

extension StoredMedicationDose {
    /// The dose event HealthKit's `event` records: its sample's identifier, its medication, its
    /// start and end, what the person logged and how, and the time its reminder was set for.
    ///
    /// - Parameter event: The dose event HealthKit gave back.
    init(_ event: HKMedicationDoseEvent) {
        self.init(
            sampleIdentifier: event.uuid,
            medication: MedicationConceptIdentifier(event.medicationConceptIdentifier),
            date: event.startDate,
            endDate: event.endDate,
            logStatus: LogStatus(event.logStatus),
            scheduleType: MedicationDose.ScheduleType(event.scheduleType),
            scheduledDate: event.scheduledDate
        )
    }
}

extension StoredMedicationDose.LogStatus {
    /// The status HealthKit's `status` means; one a later SDK adds counts as not logged, so it is
    /// never read as taken.
    ///
    /// - Parameter status: HealthKit's log status.
    package init(_ status: HKMedicationDoseEvent.LogStatus) {
        switch status {
        case .notInteracted: self = .notInteracted
        case .notificationNotSent: self = .notificationNotSent
        case .snoozed: self = .snoozed
        case .taken: self = .taken
        case .skipped: self = .skipped
        case .notLogged: self = .notLogged
        @unknown default: self = .notLogged
        }
    }
}

extension MedicationDose.ScheduleType {
    /// The schedule type HealthKit's `type` means; one a later SDK adds counts as as needed, the
    /// group the features read most warily.
    ///
    /// - Parameter type: HealthKit's schedule type.
    package init(_ type: HKMedicationDoseEvent.ScheduleType) {
        switch type {
        case .asNeeded: self = .asNeeded
        case .schedule: self = .schedule
        @unknown default: self = .asNeeded
        }
    }
}
#endif
