import Foundation
import TrainingSetModule

extension Exposure {
    // Each answers from what the hour reads whatever its value, or from what came before its day, as
    // the first eight Health events do (Exposure+Presence.swift): a measurement where it was
    // measured, the night's timing and stages only from noon (the night of the hour's day, read the
    // same for every hour), sodium and sugar only on a day the person logged them, the gap since
    // food and the water only for a person who keeps that log (a day without one says nothing of
    // what they ate or drank, and a gap or a dry day is what the event looks for), a notification
    // only on a day the heart was measured, the prodrome's symptoms once the person keeps track of
    // their symptoms.
    /// Whether one of the events read from Health's detail (sleep timing and stages, breathing, food
    /// and water, vitals, sound, UV, the ovulation test and the prodrome) came before the hour
    /// `features` are of, or `nil` when they don't say or the event isn't one of those.
    func healthDetailPresence(in features: TrainingExample.Features) -> Bool? {
        let health = features.health
        return switch self {
        case .lateBedtime:
            health.sleep.bedtimeFromUsual.map { $0 >= limit }
        case .lateWaking:
            health.sleep.wakeTimeFromUsual.map { $0 >= limit }
        case .lessDeepSleep:
            health.sleep.usualDeepSleepHours.flatMap { usual in health.sleep.deepSleepFromUsual.map { $0 + usual <= usual * share } }
        case .moreBreathingDisturbances:
            health.sleep.breathingDisturbances?.fromUsual.map { $0 >= limit }
        case .extraSodium:
            health.diet.sodium?.fromUsual.map { $0 >= limit }
        case .extraSugar:
            health.diet.sugar?.fromUsual.map { $0 >= limit }
        case .longTimeWithoutFood:
            features.time.flatMap { $0.isWakingHour ? health.diet.hoursSinceFood.map { $0 >= limit } : nil }
        case .lessWater:
            health.water.flatMap { water in health.baselines.water.map { water <= $0 * share } }
        default:
            vitalPresence(in: health)
        }
    }

    /// The vitals, the sound, the UV, the ovulation test and the prodrome.
    private func vitalPresence(in health: TrainingExample.HealthFeatures) -> Bool? {
        switch self {
        case .raisedBloodPressure:
            health.vitals.systolicBloodPressure?.fromUsual.map { $0 >= limit }
        case .lowBloodGlucose:
            health.vitals.bloodGlucose.map { $0 < limit }
        case .highHeartRateNotification:
            health.vitals.highestHeartRate.map { _ in (health.vitals.highHeartRateEvents ?? 0) > 0 }
        case .loudHeadphones:
            health.mind.headphoneAudioExposure.map { $0 >= limit }
        case .highUVIndex:
            health.uvIndex.map { $0 >= limit }
        case .positiveOvulationTest:
            health.cycle.ovulationTestPositive
        case .prodromeSymptoms:
            health.symptoms.keepsTrack ? health.prodromeSymptoms > 0 : nil
        default:
            nil
        }
    }
}

extension TrainingExample.HealthFeatures {
    /// The prodrome's symptoms noted in the day before: fatigue, changes in mood and appetite,
    /// nausea, and aches and pain elsewhere.
    fileprivate var prodromeSymptoms: Int {
        [fatigue, moodChanges, appetiteChanges, nausea, symptoms.pain].compactMap(\.self).reduce(0, +)
    }
}

// The night's fast is the longest gap between meals of every day, so a gap counts only in the hours
// most people are awake: from 10:00, by when most have eaten breakfast, to 22:00. Rejected: the
// gap from the main sleep's end (no answer for a person who logs food but not sleep), and every
// hour (the morning would always read as a long gap).
extension TrainingExample.TimeFeatures {
    /// The first hour on the clock whose gap since food counts: 10:00.
    private static let firstWakingHour = 10.0
    /// The hour on the clock from which a gap since food no longer counts: 22:00.
    private static let lastWakingHour = 22.0

    /// Whether the hour starts from 10:00 up to 22:00 on the person's clock, read back from its
    /// place on the circle to the nearest minute.
    fileprivate var isWakingHour: Bool {
        let hours = (atan2(hourSine, hourCosine) * 12 / .pi + 24).truncatingRemainder(dividingBy: 24)
        let clock = (hours * 60).rounded() / 60
        return clock >= Self.firstWakingHour && clock < Self.lastWakingHour
    }
}
