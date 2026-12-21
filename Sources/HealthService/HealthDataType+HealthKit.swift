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
    /// Hourly statistics of a quantity, in `unit`: its sum or its mean, as `options` say.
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

    // Summed where a day's amount is what matters, averaged where the level is.
    /// How the store reads this kind.
    var reading: HealthReading {
        switch self {
        case .sleep: .category(.sleepAnalysis)
        case .heartRateVariability: .quantity(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), options: .discreteAverage)
        case .restingHeartRate: .quantity(.restingHeartRate, unit: .count().unitDivided(by: .minute()), options: .discreteAverage)
        case .respiratoryRate: .quantity(.respiratoryRate, unit: .count().unitDivided(by: .minute()), options: .discreteAverage)
        case .oxygenSaturation: .quantity(.oxygenSaturation, unit: .percent(), options: .discreteAverage)
        case .wristTemperature: .quantity(.appleSleepingWristTemperature, unit: .degreeCelsius(), options: .discreteAverage)
        case .steps: .quantity(.stepCount, unit: .count(), options: .cumulativeSum)
        case .exerciseTime: .quantity(.appleExerciseTime, unit: .minute(), options: .cumulativeSum)
        case .environmentalAudioExposure:
            .quantity(.environmentalAudioExposure, unit: .decibelAWeightedSoundPressureLevel(), options: .discreteAverage)
        case .timeInDaylight: .quantity(.timeInDaylight, unit: .minute(), options: .cumulativeSum)
        case .menstrualFlow: .category(.menstrualFlow)
        case .caffeine: .quantity(.dietaryCaffeine, unit: .gramUnit(with: .milli), options: .cumulativeSum)
        case .alcoholicBeverages: .quantity(.numberOfAlcoholicBeverages, unit: .count(), options: .cumulativeSum)
        case .water: .quantity(.dietaryWater, unit: .literUnit(with: .milli), options: .cumulativeSum)
        case .stateOfMind: .stateOfMind
        case .nausea: .category(.nausea)
        case .dizziness: .category(.dizziness)
        case .fatigue: .category(.fatigue)
        case .appetiteChanges: .category(.appetiteChanges)
        case .moodChanges: .category(.moodChanges)
        }
    }
}

extension HealthSample {
    /// The hour HealthKit's `statistics` sum up, in `unit`, its sum or mean as `options` say, or
    /// `nil` when it has none; oxygen saturation in percent rather than HealthKit's fraction.
    init?(_ statistics: HKStatistics, of type: HealthDataType, unit: HKUnit, options: HKStatisticsOptions) {
        let quantity = options.contains(.cumulativeSum) ? statistics.sumQuantity() : statistics.averageQuantity()
        guard let quantity else { return nil }
        let scale: Double = type == .oxygenSaturation ? 100 : 1
        self.init(start: statistics.startDate, end: statistics.endDate, value: quantity.doubleValue(for: unit) * scale)
    }

    /// The sample HealthKit's category `sample` of `type` records, or `nil` for a record that says
    /// the person had none (a symptom not present, no change in appetite) or time in bed awake.
    ///
    /// - Parameters:
    ///   - sample: The record HealthKit gave back.
    ///   - type: The kind of data it was read as.
    package init?(_ sample: HKCategorySample, of type: HealthDataType) {
        let value: Double
        switch type {
        case .sleep:
            guard let stage = HKCategoryValueSleepAnalysis(rawValue: sample.value),
                  HKCategoryValueSleepAnalysis.allAsleepValues.contains(stage) else { return nil }
            value = 1
        case .menstrualFlow:
            value = sample.value == HKCategoryValueVaginalBleeding.none.rawValue ? 0 : 1
        case .nausea, .dizziness, .fatigue:
            guard sample.value != HKCategoryValueSeverity.notPresent.rawValue else { return nil }
            value = 1
        case .appetiteChanges:
            guard sample.value != HKCategoryValueAppetiteChanges.noChange.rawValue else { return nil }
            value = 1
        case .moodChanges:
            guard sample.value != HKCategoryValuePresence.notPresent.rawValue else { return nil }
            value = 1
        case .heartRateVariability, .restingHeartRate, .respiratoryRate, .oxygenSaturation, .wristTemperature, .steps,
             .exerciseTime, .environmentalAudioExposure, .timeInDaylight, .caffeine, .alcoholicBeverages, .water, .stateOfMind:
            // Not categories: the store never reads them as one.
            return nil
        }
        self.init(start: sample.startDate, end: sample.endDate, value: value)
    }

    /// The sample HealthKit's State of Mind log `sample` records: its valence over its time.
    ///
    /// - Parameter sample: The log HealthKit gave back.
    package init(_ sample: HKStateOfMind) {
        self.init(start: sample.startDate, end: sample.endDate, value: sample.valence)
    }
}

extension StoredMedicationDose {
    /// The dose event HealthKit's `event` records: its medication, its start, what the person
    /// logged and how, and the time its reminder was set for.
    ///
    /// - Parameter event: The dose event HealthKit gave back.
    init(_ event: HKMedicationDoseEvent) {
        self.init(
            medication: MedicationConceptIdentifier(event.medicationConceptIdentifier),
            date: event.startDate,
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
