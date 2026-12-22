import Foundation
import HealthService

extension TrainingExample {
    // A median of 24-hour spans rather than a mean of samples: one night of fever or one party
    // doesn't move it, and a measurement taken a dozen times in one span and once in the next weighs
    // each span the same. Spans that end a whole number of days before the hour, so each is read as
    // the feature it stands for is read at the hour (the 24 hours up to it), and the 24 hours up to
    // the hour, whose value a baseline is compared with, are never part of it. Rejected: a baseline
    // of every sample before the hour (the level it is compared with would pull it towards itself),
    // calendar days (a span cut at midnight reads differently from the 24 hours the feature reads),
    // and a mean (one odd span moves it).
    /// The person's usual values before an hour: the median, over 30 rolling 24-hour spans before
    /// the 24 hours up to the hour (``days``), of what the Health features would have read had the
    /// hour been that many days earlier.
    ///
    /// Span `k`, for `k` from 1 through 30, is the 24 hours that end `k` × 24 hours before the hour,
    /// so no sample in the 24 hours up to the hour, or after it, counts. Each value is `nil` when
    /// fewer than ``fewestDays`` spans give it.
    ///
    /// - A measurement's span (the heart rate variability, the resting heart rate, the wrist
    ///   temperature, the breathing disturbances during sleep, the blood pressure) reads its latest
    ///   value, as ``HealthLevelFeatures/level`` does; a span without one doesn't count.
    /// - The steps' span reads its sum; a span without any doesn't count, as the phone may have been
    ///   off. So does each dietary amount's: a span without a food logged is one the person didn't
    ///   log, rather than one they didn't eat in. And so does the water's, for the same reason.
    /// - The caffeine's and the drinks' span reads its sum, and a span without any reads 0 once the
    ///   person logged one in that span or an earlier one of the 30: those are logged by hand, only
    ///   when there is something to log. The spans before the earliest log don't count.
    public struct HealthBaselines: Hashable, Sendable {
        /// How many 24-hour spans before the 24 hours up to the hour a baseline reads: 30.
        public static let days = 30
        // A week: fewer would let two or three odd spans set what is usual.
        /// The fewest 24-hour spans that give a baseline: 7.
        public static let fewestDays = 7

        /// The usual heart rate variability (SDNN), in milliseconds.
        public let heartRateVariability: Double?
        /// The usual resting heart rate, in beats a minute.
        public let restingHeartRate: Double?
        /// The usual wrist temperature during sleep, in degrees Celsius.
        public let wristTemperature: Double?
        /// The usual steps in 24 hours.
        public let steps: Double?
        /// The usual caffeine in 24 hours, in milligrams.
        public let caffeine: Double?
        /// The usual alcoholic drinks in 24 hours.
        public let alcoholicBeverages: Double?
        /// The usual breathing disturbances during sleep, a count each hour asleep.
        public let sleepingBreathingDisturbances: Double?
        /// The usual systolic blood pressure, in millimeters of mercury.
        public let bloodPressureSystolic: Double?
        /// The usual diastolic blood pressure, in millimeters of mercury.
        public let bloodPressureDiastolic: Double?
        /// The usual dietary energy in 24 hours, in kilocalories.
        public let dietaryEnergy: Double?
        /// The usual dietary sugar in 24 hours, in grams.
        public let dietarySugar: Double?
        /// The usual dietary sodium in 24 hours, in milligrams.
        public let dietarySodium: Double?
        /// The usual dietary carbohydrates in 24 hours, in grams.
        public let dietaryCarbohydrates: Double?
        /// The usual dietary protein in 24 hours, in grams.
        public let dietaryProtein: Double?
        /// The usual dietary fat in 24 hours, in grams.
        public let dietaryFat: Double?
        /// The usual water in 24 hours, in milliliters.
        public let water: Double?

        /// The baselines, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - heartRateVariability: The usual heart rate variability, in milliseconds.
        ///   - restingHeartRate: The usual resting heart rate, in beats a minute.
        ///   - wristTemperature: The usual wrist temperature, in degrees Celsius.
        ///   - steps: The usual steps in 24 hours.
        ///   - caffeine: The usual caffeine in 24 hours, in milligrams.
        ///   - alcoholicBeverages: The usual alcoholic drinks in 24 hours.
        ///   - sleepingBreathingDisturbances: The usual breathing disturbances during sleep.
        ///   - bloodPressureSystolic: The usual systolic blood pressure, in millimeters of mercury.
        ///   - bloodPressureDiastolic: The usual diastolic blood pressure, in millimeters of mercury.
        ///   - dietaryEnergy: The usual dietary energy in 24 hours, in kilocalories.
        ///   - dietarySugar: The usual dietary sugar in 24 hours, in grams.
        ///   - dietarySodium: The usual dietary sodium in 24 hours, in milligrams.
        ///   - dietaryCarbohydrates: The usual dietary carbohydrates in 24 hours, in grams.
        ///   - dietaryProtein: The usual dietary protein in 24 hours, in grams.
        ///   - dietaryFat: The usual dietary fat in 24 hours, in grams.
        ///   - water: The usual water in 24 hours, in milliliters.
        public init(
            heartRateVariability: Double? = nil,
            restingHeartRate: Double? = nil,
            wristTemperature: Double? = nil,
            steps: Double? = nil,
            caffeine: Double? = nil,
            alcoholicBeverages: Double? = nil,
            sleepingBreathingDisturbances: Double? = nil,
            bloodPressureSystolic: Double? = nil,
            bloodPressureDiastolic: Double? = nil,
            dietaryEnergy: Double? = nil,
            dietarySugar: Double? = nil,
            dietarySodium: Double? = nil,
            dietaryCarbohydrates: Double? = nil,
            dietaryProtein: Double? = nil,
            dietaryFat: Double? = nil,
            water: Double? = nil
        ) {
            self.heartRateVariability = heartRateVariability
            self.restingHeartRate = restingHeartRate
            self.wristTemperature = wristTemperature
            self.steps = steps
            self.caffeine = caffeine
            self.alcoholicBeverages = alcoholicBeverages
            self.sleepingBreathingDisturbances = sleepingBreathingDisturbances
            self.bloodPressureSystolic = bloodPressureSystolic
            self.bloodPressureDiastolic = bloodPressureDiastolic
            self.dietaryEnergy = dietaryEnergy
            self.dietarySugar = dietarySugar
            self.dietarySodium = dietarySodium
            self.dietaryCarbohydrates = dietaryCarbohydrates
            self.dietaryProtein = dietaryProtein
            self.dietaryFat = dietaryFat
            self.water = water
        }

        /// The baselines `levels` gives at `time`, in seconds since 1970.
        ///
        /// - Complexity: O(*d* log *n*) for the *d* spans read and *n* samples a kind.
        init(levels: HealthLevels, at time: TimeInterval) {
            let windows = (1 ... Self.days).map { day in
                (after: time - Double(day + 1) * Self.day, through: time - Double(day) * Self.day)
            }
            func latest(_ type: HealthDataType) -> Double? {
                let series = levels[type]
                return Self.median(windows.compactMap { series.latest(in: series.window(after: $0.after, through: $0.through)) })
            }
            func sums(_ type: HealthDataType) -> [Double?] {
                let series = levels[type]
                return windows.map { series.sum(of: series.window(after: $0.after, through: $0.through)) }
            }
            func logged(_ type: HealthDataType) -> Double? {
                let days = sums(type)
                // The spans up to the earliest log, the latest first, each without one read as 0.
                guard let earliest = days.lastIndex(where: { $0 != nil }) else { return nil }
                return Self.median(days[...earliest].map { $0 ?? 0 })
            }
            func recorded(_ type: HealthDataType) -> Double? {
                Self.median(sums(type).compactMap(\.self))
            }
            self.init(
                heartRateVariability: latest(.heartRateVariability),
                restingHeartRate: latest(.restingHeartRate),
                wristTemperature: latest(.wristTemperature),
                steps: recorded(.steps),
                caffeine: logged(.caffeine),
                alcoholicBeverages: logged(.alcoholicBeverages),
                sleepingBreathingDisturbances: latest(.sleepingBreathingDisturbances),
                bloodPressureSystolic: latest(.bloodPressureSystolic),
                bloodPressureDiastolic: latest(.bloodPressureDiastolic),
                dietaryEnergy: recorded(.dietaryEnergy),
                dietarySugar: recorded(.dietarySugar),
                dietarySodium: recorded(.dietarySodium),
                dietaryCarbohydrates: recorded(.dietaryCarbohydrates),
                dietaryProtein: recorded(.dietaryProtein),
                dietaryFat: recorded(.dietaryFat),
                water: recorded(.water)
            )
        }

        /// The seconds in a day.
        private static let day: TimeInterval = 24 * 60 * 60

        /// The median of `values`, the mean of the two middle ones for an even count, or `nil` for
        /// fewer than ``fewestDays``.
        static func median(_ values: [Double]) -> Double? {
            guard values.count >= fewestDays else { return nil }
            let sorted = values.sorted()
            let middle = sorted.count / 2
            return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        }
    }
}
