import Foundation
import HealthService

/// Each kind of Health data's series, and the starts of the person's periods.
struct HealthLevels {
    /// Each kind's series; a kind with no samples has an empty one.
    private let series: [HealthDataType: HealthSeries]
    /// The series of the State of Mind logs that carry each group, each a part of
    /// ``HealthDataType/stateOfMind``'s.
    private let stateOfMindGroups: [StateOfMindGroup: HealthSeries]
    /// When each period started, in seconds since 1970, rising.
    let periodStarts: [TimeInterval]
    /// The doses taken from a reminder of a medication's schedule, each a sample of 1 at the moment
    /// it was taken, or `nil` when the doses weren't read.
    let scheduledDoses: HealthSeries?
    /// The doses taken as needed, each a sample of 1 at the moment it was taken, or `nil` when the
    /// doses weren't read.
    let asNeededDoses: HealthSeries?

    // A day of no flow between two days of it is still one period; more than two days of none, as
    // between two periods, is not.
    /// How long after the flow before it a flow record must start to start a period: two days.
    static let periodGap: TimeInterval = 2 * 24 * 60 * 60

    /// The series of `samples`.
    ///
    /// - Complexity: O(*n* log *n*) for *n* samples.
    init(_ samples: HealthSamples) {
        series = Dictionary(uniqueKeysWithValues: HealthDataType.allCases.map { type in
            (type, HealthSeries(samples[type], countsFromEnd: type.countsFromItsEnd))
        })
        stateOfMindGroups = Dictionary(uniqueKeysWithValues: StateOfMindGroup.allCases.map { group in
            (group, HealthSeries(samples[.stateOfMind].filter { $0.stateOfMindGroups.contains(group) }, countsFromEnd: false))
        })
        periodStarts = series[.menstrualFlow]?.runStarts(apart: Self.periodGap) ?? []
        scheduledDoses = samples.medicationDoses.map { HealthSeries(doses: $0, of: .schedule) }
        asNeededDoses = samples.medicationDoses.map { HealthSeries(doses: $0, of: .asNeeded) }
    }

    /// The series of `type`.
    subscript(type: HealthDataType) -> HealthSeries {
        // Every kind is in `series`, so the fallback never runs.
        series[type] ?? HealthSeries([], countsFromEnd: true)
    }

    /// The series of the State of Mind logs that carry `group`.
    subscript(group: StateOfMindGroup) -> HealthSeries {
        // Every group is in `stateOfMindGroups`, so the fallback never runs.
        stateOfMindGroups[group] ?? HealthSeries([], countsFromEnd: false)
    }

    // One definition for the model and Insights' short sleep, so neither reads a night the other
    // doesn't. 18 hours from the session's end reaches a night that ended in the morning from
    // any hour up to the small hours after, and no further: an hour in the small hours with the
    // person still asleep reads no night, rather than the night before last, which a migraine
    // that woke them early would have cut short on the day it came. 2 hours joins a night broken
    // by waking, and keeps a nap in the afternoon apart from it. Rejected: the time asleep in the
    // 24 hours up to the hour (a night recorded as one sample was cut at the window's start, so
    // an hour in the small hours read short), a day of the calendar (a night spans two).
    /// How long after it ends a session of sleep is the one an hour reads: 18 hours.
    static let sleepSpan: TimeInterval = 18 * 60 * 60
    /// The longest break between two records of sleep in one session, exclusive: 2 hours.
    static let sleepGap: TimeInterval = 2 * 60 * 60

    // A log kept by hand (food, water) says nothing on a day the person didn't keep it, so an hour
    // reads such a log only for a person who keeps it, decided from the days before the hour's day
    // alone: read from the hour's own day too, a day logged would always answer and a day missed
    // (the low intake the event asks about) only for a habitual logger. 5 of 7 lets a busy day or
    // two pass. Rejected: any day logged in the week (one entry would make every gap since a fast),
    // the day itself (as above).
    /// How many days before an hour's day a log kept by hand is looked for: 7.
    static let logDays = 7
    /// The fewest of those days with a log that make it a kept one: 5.
    static let fewestLoggedDays = 5

    /// Whether the person keeps a log of `types`: logged one of them on at least
    /// ``fewestLoggedDays`` of the ``logDays`` days before `time`'s day in `calendar`.
    func keepsLog(of types: [HealthDataType], before time: TimeInterval, in calendar: Calendar) -> Bool {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: time))
        let loggedDays = (1 ... Self.logDays).count { daysBefore in
            guard let start = calendar.date(byAdding: .day, value: -daysBefore, to: today),
                  let end = calendar.date(byAdding: .day, value: 1 - daysBefore, to: today) else { return false }
            return types.contains { type in
                !self[type].window(after: start.timeIntervalSince1970.nextDown, through: end.timeIntervalSince1970.nextDown).isEmpty
            }
        }
        return loggedDays >= Self.fewestLoggedDays
    }

    /// The person's main sleep before `time`: of the sessions of sleep that ended in the
    /// ``sleepSpan`` up to it, the one with the longest time asleep, or `nil` when none did.
    func mainSleep(at time: TimeInterval) -> SleepSession? {
        self[.sleep].longestSession(endingWithin: Self.sleepSpan, before: time, joiningGapsUnder: Self.sleepGap)
    }
}

extension HealthDataType {
    // What a prediction made at an hour could have read then. A measurement is in Health once it
    // ends: an hour's total once the hour is over, a night's sleep once the person wakes. A record
    // of a day or a moment (a day's flow, a symptom, a mood) is in Health from the moment it names,
    // though it may run on: a day's flow runs to midnight.
    /// Whether a sample of this kind counts from its end rather than its start.
    fileprivate var countsFromItsEnd: Bool {
        switch self {
        case .menstrualFlow, .stateOfMind, .nausea, .dizziness, .fatigue, .appetiteChanges, .moodChanges, .lowerBackPain,
             .chestTightnessOrPain, .hotFlashes, .nightSweats, .chills, .fever, .abdominalCramps, .bloating, .constipation, .diarrhea,
             .sleepChanges, .memoryLapse, .runnyNose, .sinusCongestion, .soreThroat, .coughing, .wheezing, .acne, .breastPain,
             .pelvicPain, .skippedHeartbeat, .rapidPoundingOrFlutteringHeartbeat, .shortnessOfBreath, .vomiting, .heartburn,
             .lossOfSmell, .lossOfTaste, .generalizedBodyAche, .fainting, .vaginalDryness, .hairLoss, .drySkin,
             .bladderIncontinence, .ovulationTestResult, .cervicalMucusQuality, .intermenstrualBleeding, .contraceptive,
             .pregnancy, .lactation, .sexualActivity:
            false
        // A high heart rate event and a mindful session are known once over, as a measurement is.
        case .sleep, .heartRateVariability, .restingHeartRate, .respiratoryRate, .oxygenSaturation, .wristTemperature, .steps,
             .exerciseTime, .environmentalAudioExposure, .timeInDaylight, .caffeine, .alcoholicBeverages, .water, .sleepInBed,
             .sleepAwake, .deepSleep, .remSleep, .sleepingBreathingDisturbances, .dietaryEnergy, .dietarySugar, .dietarySodium,
             .dietaryCarbohydrates, .dietaryProtein, .dietaryFat, .bloodPressureSystolic, .bloodPressureDiastolic, .bloodGlucose,
             .bodyTemperature, .walkingHeartRateAverage, .heartRate, .highHeartRateEvent, .vo2Max, .physicalEffort, .standTime,
             .activeEnergy, .bodyMass, .mindfulSession, .headphoneAudioExposure, .uvExposure:
            true
        }
    }
}

extension HealthSeries {
    // A dose is a moment: in Health from when it was taken.
    /// The series of the doses in `doses` logged as `scheduleType`, each a sample of 1 counting from
    /// when it was taken.
    fileprivate init(doses: [MedicationDose], of scheduleType: MedicationDose.ScheduleType) {
        self.init(
            doses.filter { $0.scheduleType == scheduleType }.map { HealthSample(start: $0.date, end: $0.date, value: 1) },
            countsFromEnd: false
        )
    }
}
