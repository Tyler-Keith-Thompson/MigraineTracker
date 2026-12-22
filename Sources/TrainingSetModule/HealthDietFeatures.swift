import Foundation
import HealthService

extension TrainingExample {
    // The day's totals against the person's own usual, as a food log's amounts vary by who logs and
    // how carefully: 2,000 kcal is a light day for one person and a heavy one for another. The hours
    // since the last food stand for a skipped or late meal, which the literature names; they come
    // from Health's hourly totals, so they are whole hours, counted from the end of the hour logged
    // in. They are read only for a person who keeps a food log (HealthLevels.keepsLog), decided from
    // the days before the hour's day, so whether an hour has them never turns on how long ago the
    // person ate: a gap is a gap whatever its length, up to 48 hours, past which every gap reads as
    // 48. Rejected: a fasting flag (a cut-off to choose, and the hours say more), each amount's
    // level alone (no usual to read it against), the hours only while food was logged in the day
    // before (a long gap, the very thing measured, read as missing), no cap (a log kept and then
    // dropped would read as a fast of weeks).
    /// What the person ate in the 24 hours up to an hour: each amount and how it compares with their
    /// usual (``HealthBaselines``), and how long ago they last logged food.
    ///
    /// Each is `nil` when Health holds nothing for it in the span it reads.
    public struct HealthDietFeatures: Hashable, Sendable {
        /// The dietary energy, in kilocalories.
        public let energy: HealthValueFeatures?
        /// The dietary sugar, in grams.
        public let sugar: HealthValueFeatures?
        /// The dietary sodium, in milligrams.
        public let sodium: HealthValueFeatures?
        /// The dietary carbohydrates, in grams.
        public let carbohydrates: HealthValueFeatures?
        /// The dietary protein, in grams.
        public let protein: HealthValueFeatures?
        /// The dietary fat, in grams.
        public let fat: HealthValueFeatures?
        /// The hours from the end of the latest hour any of these was logged in to the hour, up to
        /// ``hoursSinceFoodCap``, which a longer gap reads as; `nil` unless the person keeps a food
        /// log: one logged on at least 5 of the 7 days before the hour's day.
        public let hoursSinceFood: Double?
        /// The longest gap since food the features tell apart: 48 hours.
        public static let hoursSinceFoodCap: Double = 48

        /// The diet's features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - energy: The dietary energy and how it compares with the usual.
        ///   - sugar: The dietary sugar and how it compares with the usual.
        ///   - sodium: The dietary sodium and how it compares with the usual.
        ///   - carbohydrates: The dietary carbohydrates and how they compare with the usual.
        ///   - protein: The dietary protein and how it compares with the usual.
        ///   - fat: The dietary fat and how it compares with the usual.
        ///   - hoursSinceFood: The hours since food was last logged.
        public init(
            energy: HealthValueFeatures? = nil,
            sugar: HealthValueFeatures? = nil,
            sodium: HealthValueFeatures? = nil,
            carbohydrates: HealthValueFeatures? = nil,
            protein: HealthValueFeatures? = nil,
            fat: HealthValueFeatures? = nil,
            hoursSinceFood: Double? = nil
        ) {
            self.energy = energy
            self.sugar = sugar
            self.sodium = sodium
            self.carbohydrates = carbohydrates
            self.protein = protein
            self.fat = fat
            self.hoursSinceFood = hoursSinceFood
        }

        /// The features `levels` gives at `time`, against `baselines`, its day counted in `calendar`.
        init(levels: HealthLevels, at time: TimeInterval, baselines: HealthBaselines, in calendar: Calendar) {
            func window(_ type: HealthDataType) -> Range<Int> {
                levels[type].window(after: time - Self.day, through: time)
            }
            func amount(_ type: HealthDataType, usual: Double?) -> HealthValueFeatures? {
                HealthValueFeatures(levels[type].sum(of: window(type)), usual: usual)
            }
            let cap = Self.hoursSinceFoodCap * HourlyLevels.secondsPerHour
            let latestFood = Self.foodKinds.compactMap { levels[$0].latestTime(in: levels[$0].window(after: time - cap, through: time)) }.max()
            let keepsLog = levels.keepsLog(of: Self.foodKinds, before: time, in: calendar)
            self.init(
                energy: amount(.dietaryEnergy, usual: baselines.dietaryEnergy),
                sugar: amount(.dietarySugar, usual: baselines.dietarySugar),
                sodium: amount(.dietarySodium, usual: baselines.dietarySodium),
                carbohydrates: amount(.dietaryCarbohydrates, usual: baselines.dietaryCarbohydrates),
                protein: amount(.dietaryProtein, usual: baselines.dietaryProtein),
                fat: amount(.dietaryFat, usual: baselines.dietaryFat),
                hoursSinceFood: keepsLog ? latestFood.map { (time - $0) / HourlyLevels.secondsPerHour } ?? Self.hoursSinceFoodCap : nil
            )
        }

        /// The seconds in a day.
        private static let day: TimeInterval = 24 * 60 * 60
        /// The kinds a food log writes.
        static let foodKinds: [HealthDataType] = [
            .dietaryEnergy, .dietarySugar, .dietarySodium, .dietaryCarbohydrates, .dietaryProtein, .dietaryFat
        ]
    }
}
