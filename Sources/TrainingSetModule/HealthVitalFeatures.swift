import Foundation
import HealthService

extension TrainingExample {
    // The levels a person measures now and then (blood pressure, glucose, temperature) as the latest
    // in the day, as the heart's are; the activity as the day's totals; the heart rate as the day's
    // highest, since its mean an hour hides a spike. VO2 max is estimated every few days at most, so
    // it reads the latest of 30. Body mass only as its change over 30 days, never a level: a weight
    // says nothing of a migraine that its change (illness, dieting) doesn't, and the app never shows
    // or keeps it. Rejected: the blood glucose's mean (a range says more of a swing), body mass's
    // level, and the walking heart rate's change (a day's walks vary).
    /// The person's vitals and activity before an hour.
    ///
    /// Each is `nil` when Health holds nothing for it in the span it reads.
    public struct HealthVitalFeatures: Hashable, Sendable {
        /// The latest systolic blood pressure in the 24 hours up to the hour, in millimeters of
        /// mercury, against the usual.
        public let systolicBloodPressure: HealthValueFeatures?
        /// The latest diastolic blood pressure in the 24 hours up to the hour, in millimeters of
        /// mercury, against the usual.
        public let diastolicBloodPressure: HealthValueFeatures?
        /// The latest hour's blood glucose in the 24 hours up to the hour, in milligrams a deciliter.
        public let bloodGlucose: Double?
        /// The highest hour's blood glucose less the lowest's in the 24 hours up to the hour, in
        /// milligrams a deciliter; 0 for one hour.
        public let bloodGlucoseRange: Double?
        /// The latest body temperature in the 24 hours up to the hour, in degrees Celsius.
        public let bodyTemperature: Double?
        /// The latest walking heart rate in the 24 hours up to the hour, in beats a minute.
        public let walkingHeartRate: Double?
        /// The highest heart rate in the 24 hours up to the hour, in beats a minute.
        public let highestHeartRate: Double?
        /// The high heart rate events in the 24 hours up to the hour.
        public let highHeartRateEvents: Int?
        /// The latest VO2 max in the 30 days up to the hour, in milliliters a kilogram a minute.
        public let vo2Max: Double?
        /// The mean physical effort of the hours with any in the 24 hours up to the hour, in
        /// kilocalories a kilogram an hour.
        public let physicalEffort: Double?
        /// The minutes standing in the 24 hours up to the hour.
        public let standMinutes: Double?
        /// The active energy burned in the 24 hours up to the hour, in kilocalories.
        public let activeEnergy: Double?
        /// The latest body mass in the 30 days up to the hour less the latest in the 30 days before
        /// those, in kilograms.
        public let bodyMassChange: Double?

        /// The vitals' features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - systolicBloodPressure: The systolic blood pressure and how it compares with the usual.
        ///   - diastolicBloodPressure: The diastolic blood pressure and how it compares with the
        ///     usual.
        ///   - bloodGlucose: The latest blood glucose.
        ///   - bloodGlucoseRange: The blood glucose's range over the day.
        ///   - bodyTemperature: The latest body temperature.
        ///   - walkingHeartRate: The latest walking heart rate.
        ///   - highestHeartRate: The day's highest heart rate.
        ///   - highHeartRateEvents: The day's high heart rate events.
        ///   - vo2Max: The latest VO2 max.
        ///   - physicalEffort: The day's mean physical effort.
        ///   - standMinutes: The day's minutes standing.
        ///   - activeEnergy: The day's active energy.
        ///   - bodyMassChange: The body mass's change over 30 days.
        public init(
            systolicBloodPressure: HealthValueFeatures? = nil,
            diastolicBloodPressure: HealthValueFeatures? = nil,
            bloodGlucose: Double? = nil,
            bloodGlucoseRange: Double? = nil,
            bodyTemperature: Double? = nil,
            walkingHeartRate: Double? = nil,
            highestHeartRate: Double? = nil,
            highHeartRateEvents: Int? = nil,
            vo2Max: Double? = nil,
            physicalEffort: Double? = nil,
            standMinutes: Double? = nil,
            activeEnergy: Double? = nil,
            bodyMassChange: Double? = nil
        ) {
            self.systolicBloodPressure = systolicBloodPressure
            self.diastolicBloodPressure = diastolicBloodPressure
            self.bloodGlucose = bloodGlucose
            self.bloodGlucoseRange = bloodGlucoseRange
            self.bodyTemperature = bodyTemperature
            self.walkingHeartRate = walkingHeartRate
            self.highestHeartRate = highestHeartRate
            self.highHeartRateEvents = highHeartRateEvents
            self.vo2Max = vo2Max
            self.physicalEffort = physicalEffort
            self.standMinutes = standMinutes
            self.activeEnergy = activeEnergy
            self.bodyMassChange = bodyMassChange
        }

        /// The features `levels` gives at `time`, against `baselines`.
        init(levels: HealthLevels, at time: TimeInterval, baselines: HealthBaselines) {
            func window(_ type: HealthDataType, days: Double = 1) -> Range<Int> {
                levels[type].window(after: time - days * Self.day, through: time)
            }
            func latest(_ type: HealthDataType, days: Double = 1) -> Double? {
                levels[type].latest(in: window(type, days: days))
            }
            func sum(_ type: HealthDataType) -> Double? {
                levels[type].sum(of: window(type))
            }
            let glucose = levels[.bloodGlucose]
            let glucoseWindow = window(.bloodGlucose)
            let mass = levels[.bodyMass]
            let massSpan = Self.bodyMassSpanInDays * Self.day
            let massBefore = mass.latest(in: mass.window(after: time - 2 * massSpan, through: time - massSpan))
            self.init(
                systolicBloodPressure: HealthValueFeatures(latest(.bloodPressureSystolic), usual: baselines.bloodPressureSystolic),
                diastolicBloodPressure: HealthValueFeatures(latest(.bloodPressureDiastolic), usual: baselines.bloodPressureDiastolic),
                bloodGlucose: glucose.latest(in: glucoseWindow),
                bloodGlucoseRange: glucose.maximum(of: glucoseWindow).flatMap { high in glucose.minimum(of: glucoseWindow).map { high - $0 } },
                bodyTemperature: latest(.bodyTemperature),
                walkingHeartRate: latest(.walkingHeartRateAverage),
                highestHeartRate: levels[.heartRate].maximum(of: window(.heartRate)),
                highHeartRateEvents: levels[.highHeartRateEvent].count(of: window(.highHeartRateEvent)),
                vo2Max: latest(.vo2Max, days: Self.vo2MaxSpanInDays),
                physicalEffort: levels[.physicalEffort].mean(of: window(.physicalEffort)),
                standMinutes: sum(.standTime),
                activeEnergy: sum(.activeEnergy),
                bodyMassChange: latest(.bodyMass, days: Self.bodyMassSpanInDays).flatMap { now in massBefore.map { now - $0 } }
            )
        }

        /// The seconds in a day.
        private static let day: TimeInterval = 24 * 60 * 60
        /// How many days back the latest VO2 max is looked for: 30.
        private static let vo2MaxSpanInDays: Double = 30
        /// How many days the body mass's change spans: 30.
        private static let bodyMassSpanInDays: Double = 30
    }
}
