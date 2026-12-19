import Foundation
import HealthService

/// Each kind of Health data's series, and the starts of the person's periods.
struct HealthLevels {
    /// Each kind's series; a kind with no samples has an empty one.
    private let series: [HealthDataType: HealthSeries]
    /// When each period started, in seconds since 1970, rising.
    let periodStarts: [TimeInterval]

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
        periodStarts = series[.menstrualFlow]?.runStarts(apart: Self.periodGap) ?? []
    }

    /// The series of `type`.
    subscript(type: HealthDataType) -> HealthSeries {
        // Every kind is in `series`, so the fallback never runs.
        series[type] ?? HealthSeries([], countsFromEnd: true)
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
        case .menstrualFlow, .stateOfMind, .nausea, .dizziness, .fatigue, .appetiteChanges, .moodChanges: false
        case .sleep, .heartRateVariability, .restingHeartRate, .respiratoryRate, .oxygenSaturation, .wristTemperature, .steps,
             .exerciseTime, .environmentalAudioExposure, .timeInDaylight, .caffeine, .alcoholicBeverages, .water: true
        }
    }
}
