import Foundation
import HealthService

extension TrainingExample {
    // Each read only from what Health held by the hour, as a prediction made then would have: a
    // measurement from its end, a record of a day or a moment from its start (HealthLevels).
    // Rejected: a level at the hour for the quantities measured now and then (the heart rate
    // variability a few times a day, the wrist temperature once a night), which would be missing
    // most hours; the latest in the day before stands for the level instead.
    /// What the Health data the person shares says before an hour: their sleep and its detail, their
    /// heart and breathing at rest, their activity, the noise, daylight and UV around them, their
    /// cycle, what they ate and drank, their mood and mindfulness, their vitals, their symptoms and
    /// the doses they took of the medications they share.
    ///
    /// Each is `nil` when Health holds nothing for it in the span it reads: when the person didn't
    /// let the app read that kind, or nothing recorded it. HealthKit never says which.
    public struct HealthFeatures: Hashable, Sendable {
        /// Hours asleep in the person's main sleep before the hour: of the sessions of sleep that
        /// ended in the 18 hours up to it, the longest. A session is a run of records each less than
        /// 2 hours after the ones before it, overlapping records counted once, and counts once it is
        /// over, so a night still under way at the hour doesn't; `nil` when none ended then.
        public let sleepHours: Double?
        /// The heart rate variability (SDNN), in milliseconds.
        public let heartRateVariability: HealthLevelFeatures?
        /// The resting heart rate, in beats a minute.
        public let restingHeartRate: HealthLevelFeatures?
        /// The respiratory rate, in breaths a minute.
        public let respiratoryRate: HealthLevelFeatures?
        /// The blood oxygen saturation, in percent.
        public let oxygenSaturation: HealthLevelFeatures?
        /// The wrist temperature during sleep, in degrees Celsius.
        public let wristTemperature: HealthLevelFeatures?
        /// The steps taken in the 24 hours up to the hour.
        public let steps: Double?
        /// The minutes of exercise in the 24 hours up to the hour.
        public let exerciseMinutes: Double?
        /// The mean sound level around the person in the 24 hours up to the hour, in A-weighted
        /// decibels, each hour weighed the same.
        public let environmentalAudioExposure: Double?
        /// The minutes in daylight in the 24 hours up to the hour.
        public let daylightMinutes: Double?
        /// The caffeine in the 24 hours up to the hour, in milligrams.
        public let caffeine: Double?
        /// The alcoholic drinks in the 24 hours up to the hour.
        public let alcoholicBeverages: Double?
        /// The water in the 24 hours up to the hour, in milliliters: 0 when none was logged then, and
        /// `nil` unless the person keeps a water log (one logged on at least 5 of the 7 days before
        /// the hour's day), as a day without a log says nothing of what they drank.
        public let water: Double?
        /// Whether a flow record started on the hour's day, up to the hour, once the person keeps
        /// track: `nil` unless a record of flow or of none started in the 60 days before that day.
        public let menstrualFlowToday: Bool?
        /// The days from the start of the latest period that started by the hour, `nil` past 60. A
        /// period starts with a flow record more than two days after the flow record before it.
        public let daysSincePeriodStarted: Double?
        /// The valence of the latest State of Mind log in the 24 hours up to the hour, -1 very
        /// unpleasant through 1 very pleasant; of logs at the same moment, the lowest.
        public let stateOfMindValence: Double?
        /// The nausea the person noted in the 24 hours up to the hour.
        public let nausea: Int?
        /// The dizziness the person noted in the 24 hours up to the hour.
        public let dizziness: Int?
        /// The fatigue the person noted in the 24 hours up to the hour.
        public let fatigue: Int?
        /// The changes in appetite the person noted in the 24 hours up to the hour.
        public let appetiteChanges: Int?
        /// The changes in mood the person noted in the 24 hours up to the hour.
        public let moodChanges: Int?
        /// The doses taken from a reminder of a medication's schedule in the 24 hours up to the
        /// hour: 0 when the doses were read and none was taken then, `nil` when they weren't read.
        public let scheduledDoses: Int?
        /// The hours from the latest dose taken from a reminder to the hour, `nil` when none was
        /// taken in the 72 hours up to it or the doses weren't read.
        public let hoursSinceScheduledDose: Double?
        /// The doses taken as needed in the 30 days that end the label's horizon
        /// (``TrainingSet/horizonInHours``) before the hour: 0 when the doses were read and none was
        /// taken then, `nil` when they weren't read.
        public let asNeededDoses: Int?
        /// The hours from the latest dose taken as needed, the label's horizon before the hour or
        /// earlier, to the hour, `nil` when none was taken in the 30 days that end the horizon
        /// before it or the doses weren't read.
        public let hoursSinceAsNeededDose: Double?
        /// The person's usual values: the median over 30 rolling 24-hour spans before the 24 hours up
        /// to the hour, which nothing in those 24 hours or after the hour moves; each `nil` without
        /// enough spans.
        public let baselines: HealthBaselines
        /// The main sleep in detail: its time in bed, its stages, its timing against the usual, and
        /// the breathing disturbances during sleep.
        public let sleep: HealthSleepFeatures
        /// The other symptoms the person noted, in groups.
        public let symptoms: HealthSymptomFeatures
        /// The cycle beside the menstrual flow.
        public let cycle: HealthCycleFeatures
        /// What the person ate.
        public let diet: HealthDietFeatures
        /// The person's vitals and activity.
        public let vitals: HealthVitalFeatures
        /// The person's mindfulness, State of Mind groups and headphone sound.
        public let mind: HealthMindFeatures
        /// The highest UV index the person was exposed to in the 24 hours up to the hour.
        public let uvIndex: Double?

        /// The Health features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - sleepHours: The hours asleep in the main sleep before the hour.
        ///   - heartRateVariability: The heart rate variability's features, in milliseconds.
        ///   - restingHeartRate: The resting heart rate's features, in beats a minute.
        ///   - respiratoryRate: The respiratory rate's features, in breaths a minute.
        ///   - oxygenSaturation: The blood oxygen's features, in percent.
        ///   - wristTemperature: The wrist temperature's features, in degrees Celsius.
        ///   - steps: The steps in the day before.
        ///   - exerciseMinutes: The minutes of exercise in the day before.
        ///   - environmentalAudioExposure: The mean sound level in the day before, in decibels.
        ///   - daylightMinutes: The minutes in daylight in the day before.
        ///   - caffeine: The caffeine in the day before, in milligrams.
        ///   - alcoholicBeverages: The alcoholic drinks in the day before.
        ///   - water: The water in the day before, in milliliters.
        ///   - menstrualFlowToday: Whether a flow record started on the hour's day.
        ///   - daysSincePeriodStarted: The days since the latest period started.
        ///   - stateOfMindValence: The latest mood's valence in the day before.
        ///   - nausea: The nausea noted in the day before.
        ///   - dizziness: The dizziness noted in the day before.
        ///   - fatigue: The fatigue noted in the day before.
        ///   - appetiteChanges: The changes in appetite noted in the day before.
        ///   - moodChanges: The changes in mood noted in the day before.
        ///   - scheduledDoses: The doses taken from a reminder in the day before.
        ///   - hoursSinceScheduledDose: The hours since the latest dose taken from a reminder.
        ///   - asNeededDoses: The doses taken as needed in the 30 days before the horizon before.
        ///   - hoursSinceAsNeededDose: The hours since the latest dose taken as needed before the
        ///     horizon before.
        ///   - baselines: The person's usual values over the 30 rolling 24-hour spans before the 24
        ///     hours up to the hour.
        ///   - sleep: The main sleep in detail; every feature missing unless given.
        ///   - symptoms: The other symptoms in groups; every feature missing unless given.
        ///   - cycle: The cycle beside the flow; every feature missing unless given.
        ///   - diet: What the person ate; every feature missing unless given.
        ///   - vitals: The vitals and activity; every feature missing unless given.
        ///   - mind: The mindfulness, mood groups and headphone sound; every feature missing unless
        ///     given.
        ///   - uvIndex: The day's highest UV index.
        public init(
            sleepHours: Double? = nil,
            heartRateVariability: HealthLevelFeatures? = nil,
            restingHeartRate: HealthLevelFeatures? = nil,
            respiratoryRate: HealthLevelFeatures? = nil,
            oxygenSaturation: HealthLevelFeatures? = nil,
            wristTemperature: HealthLevelFeatures? = nil,
            steps: Double? = nil,
            exerciseMinutes: Double? = nil,
            environmentalAudioExposure: Double? = nil,
            daylightMinutes: Double? = nil,
            caffeine: Double? = nil,
            alcoholicBeverages: Double? = nil,
            water: Double? = nil,
            menstrualFlowToday: Bool? = nil,
            daysSincePeriodStarted: Double? = nil,
            stateOfMindValence: Double? = nil,
            nausea: Int? = nil,
            dizziness: Int? = nil,
            fatigue: Int? = nil,
            appetiteChanges: Int? = nil,
            moodChanges: Int? = nil,
            scheduledDoses: Int? = nil,
            hoursSinceScheduledDose: Double? = nil,
            asNeededDoses: Int? = nil,
            hoursSinceAsNeededDose: Double? = nil,
            baselines: HealthBaselines = HealthBaselines(),
            sleep: HealthSleepFeatures = HealthSleepFeatures(),
            symptoms: HealthSymptomFeatures = HealthSymptomFeatures(),
            cycle: HealthCycleFeatures = HealthCycleFeatures(),
            diet: HealthDietFeatures = HealthDietFeatures(),
            vitals: HealthVitalFeatures = HealthVitalFeatures(),
            mind: HealthMindFeatures = HealthMindFeatures(),
            uvIndex: Double? = nil
        ) {
            self.sleepHours = sleepHours
            self.heartRateVariability = heartRateVariability
            self.restingHeartRate = restingHeartRate
            self.respiratoryRate = respiratoryRate
            self.oxygenSaturation = oxygenSaturation
            self.wristTemperature = wristTemperature
            self.steps = steps
            self.exerciseMinutes = exerciseMinutes
            self.environmentalAudioExposure = environmentalAudioExposure
            self.daylightMinutes = daylightMinutes
            self.caffeine = caffeine
            self.alcoholicBeverages = alcoholicBeverages
            self.water = water
            self.menstrualFlowToday = menstrualFlowToday
            self.daysSincePeriodStarted = daysSincePeriodStarted
            self.stateOfMindValence = stateOfMindValence
            self.nausea = nausea
            self.dizziness = dizziness
            self.fatigue = fatigue
            self.appetiteChanges = appetiteChanges
            self.moodChanges = moodChanges
            self.scheduledDoses = scheduledDoses
            self.hoursSinceScheduledDose = hoursSinceScheduledDose
            self.asNeededDoses = asNeededDoses
            self.hoursSinceAsNeededDose = hoursSinceAsNeededDose
            self.baselines = baselines
            self.sleep = sleep
            self.symptoms = symptoms
            self.cycle = cycle
            self.diet = diet
            self.vitals = vitals
            self.mind = mind
            self.uvIndex = uvIndex
        }

        /// The features `levels` gives at `hour`, its day counted in `calendar`, the doses taken as
        /// needed read only up to `horizon` seconds, the label's horizon, before it.
        init(levels: HealthLevels, at hour: Int, horizon: TimeInterval, in calendar: Calendar) {
            let time = HourlyLevels.time(ofHour: hour)
            let dayBefore = time - Self.day
            func window(_ type: HealthDataType) -> Range<Int> { levels[type].window(after: dayBefore, through: time) }
            func level(_ type: HealthDataType) -> HealthLevelFeatures? { HealthLevelFeatures(series: levels[type], at: time) }
            func count(_ type: HealthDataType) -> Int? { levels[type].count(of: window(type)) }
            func hoursBefore(_ doseTime: TimeInterval) -> Double { (time - doseTime) / HourlyLevels.secondsPerHour }
            let asNeededEnd = time - horizon
            let scheduled = levels.scheduledDoses
            let asNeeded = levels.asNeededDoses
            let baselines = HealthBaselines(levels: levels, at: time)
            self.init(
                sleepHours: Self.sleepHours(levels, at: time),
                heartRateVariability: level(.heartRateVariability),
                restingHeartRate: level(.restingHeartRate),
                respiratoryRate: level(.respiratoryRate),
                oxygenSaturation: level(.oxygenSaturation),
                wristTemperature: level(.wristTemperature),
                steps: levels[.steps].sum(of: window(.steps)),
                exerciseMinutes: levels[.exerciseTime].sum(of: window(.exerciseTime)),
                environmentalAudioExposure: levels[.environmentalAudioExposure].mean(of: window(.environmentalAudioExposure)),
                daylightMinutes: levels[.timeInDaylight].sum(of: window(.timeInDaylight)),
                caffeine: levels[.caffeine].sum(of: window(.caffeine)),
                alcoholicBeverages: levels[.alcoholicBeverages].sum(of: window(.alcoholicBeverages)),
                water: levels.keepsLog(of: [.water], before: time, in: calendar) ? levels[.water].sum(of: window(.water)) ?? 0 : nil,
                menstrualFlowToday: Self.menstrualFlowToday(levels[.menstrualFlow], at: time, in: calendar),
                daysSincePeriodStarted: Self.daysSincePeriodStarted(levels.periodStarts, at: time),
                stateOfMindValence: levels[.stateOfMind].latest(in: window(.stateOfMind)),
                nausea: count(.nausea),
                dizziness: count(.dizziness),
                fatigue: count(.fatigue),
                appetiteChanges: count(.appetiteChanges),
                moodChanges: count(.moodChanges),
                scheduledDoses: scheduled.map { $0.window(after: dayBefore, through: time).count },
                hoursSinceScheduledDose: scheduled
                    .flatMap { $0.latestTime(in: $0.window(after: time - Self.scheduledDoseSpan, through: time)) }
                    .map(hoursBefore),
                asNeededDoses: asNeeded.map { $0.window(after: asNeededEnd - Self.asNeededDoseSpan, through: asNeededEnd).count },
                hoursSinceAsNeededDose: asNeeded
                    .flatMap { $0.latestTime(in: $0.window(after: asNeededEnd - Self.asNeededDoseSpan, through: asNeededEnd)) }
                    .map(hoursBefore),
                baselines: baselines,
                sleep: HealthSleepFeatures(levels: levels, at: time, baselines: baselines, in: calendar),
                symptoms: HealthSymptomFeatures(levels: levels, at: time),
                cycle: HealthCycleFeatures(levels: levels, at: time),
                diet: HealthDietFeatures(levels: levels, at: time, baselines: baselines, in: calendar),
                vitals: HealthVitalFeatures(levels: levels, at: time, baselines: baselines),
                mind: HealthMindFeatures(levels: levels, at: time),
                uvIndex: levels[.uvExposure].maximum(of: window(.uvExposure))
            )
        }

        // HealthKit gives a medication no class (its concept holds a name, a form such as a tablet,
        // and codings such as RxNorm's), so the doses are grouped by how the person logged them,
        // which every dose carries: from a reminder of a schedule, as a preventive is taken, or as
        // needed, as a pain reliever or a triptan is. Two groups whatever the person takes, so the
        // feature set's width never depends on their medicines. Rejected: one group of every dose
        // (a daily preventive would drown the rare dose for an attack), a group per medication (the
        // width would follow the person's list), classes from RxNorm codes (a table of drugs to keep,
        // and nothing for a name the person typed).
        //
        // A dose taken as needed is often taken because an attack is starting, before it is logged,
        // so a dose in the hours before a logged start would tell the model of the migraine itself.
        // The as-needed doses are read only up to the label's horizon before the hour, so a dose
        // counted is always more than the horizon before any start the hour's label covers, as a
        // count over the 30 days before that (how often the person needs them) and how long ago the
        // last was. Rejected: a fixed day (a longer horizon's label would cover a dose it counts).
        // Counts are 0 once the doses were read, so a person who shares medications and took none is
        // told apart from one who shares none. A dose from a reminder comes when the schedule says, not when pain
        // does, so its doses count up to the hour. Rejected: as-needed doses up to the hour (the
        // label's own attack), leaving as-needed doses out (frequent use over weeks is what comes
        // before medication overuse headache). The features join the other Health data in the full
        // set alone, past 30 migraines, so few migraines never fit them.
        /// How far back a dose from a reminder is looked for: 72 hours.
        private static let scheduledDoseSpan: TimeInterval = 3 * day
        /// How long before the day before the hour the doses taken as needed are counted over: 30
        /// days.
        private static let asNeededDoseSpan: TimeInterval = 30 * day

        /// The hours asleep in the main sleep `levels` holds before `time`, or `nil` when none ended
        /// in the sleep span up to it.
        private static func sleepHours(_ levels: HealthLevels, at time: TimeInterval) -> Double? {
            levels.mainSleep(at: time).map { $0.asleep / HourlyLevels.secondsPerHour }
        }

        /// The seconds in a day.
        private static let day: TimeInterval = 24 * 60 * 60
        /// How many days after a period started the days since it are known, and how far back a
        /// flow record says the person keeps track: 60.
        private static let periodSpanInDays: Double = 60

        /// The days from the latest of `periodStarts` at or before `time`, or `nil` when none is
        /// within ``periodSpanInDays``.
        private static func daysSincePeriodStarted(_ periodStarts: [TimeInterval], at time: TimeInterval) -> Double? {
            let after = HealthSeries.firstIndex(in: periodStarts) { $0 > time }
            guard after > 0 else { return nil }
            let days = (time - periodStarts[after - 1]) / day
            return days <= periodSpanInDays ? days : nil
        }

        // Whether the person keeps track is read from the days before the hour's day alone. Read
        // from today's records too, a flow day always had an answer and a day without flow only when
        // the person kept track, so whether an hour had one depended on the flow it asks about
        // (Insights' case-crossover pairs and ordinary days would keep flow days the others lose).
        // Rejected: a period started in the 60 days up to the hour (today's flow starts one), a
        // record of no flow today (only a day without flow has one).
        /// Whether a flow record of `flow` started on `time`'s day in `calendar` by `time`, or `nil`
        /// when no record of flow or of none started in the ``periodSpanInDays`` before that day.
        private static func menstrualFlowToday(_ flow: HealthSeries, at time: TimeInterval, in calendar: Calendar) -> Bool? {
            let dayStart = calendar.startOfDay(for: Date(timeIntervalSince1970: time)).timeIntervalSince1970
            guard !flow.window(after: dayStart - periodSpanInDays * day, through: dayStart.nextDown).isEmpty else {
                return nil
            }
            return flow.holdsPositive(flow.window(after: dayStart.nextDown, through: time))
        }
    }

    /// One Health quantity measured now and then: its latest value in the day before an hour, and
    /// how that differs from the latest in the day before that.
    public struct HealthLevelFeatures: Hashable, Sendable {
        /// The latest value that ended in the 24 hours up to the hour.
        public let level: Double
        /// The level less the latest value that ended in the 24 hours before those, so negative
        /// when it fell, or `nil` when there is none then.
        public let twentyFourHourChange: Double?

        /// One quantity's features, as given.
        ///
        /// - Parameters:
        ///   - level: The latest value in the day before the hour.
        ///   - twentyFourHourChange: The change from the day before that, or `nil`.
        public init(level: Double, twentyFourHourChange: Double?) {
            self.level = level
            self.twentyFourHourChange = twentyFourHourChange
        }

        /// The features `series` gives at `time`, or `nil` when it has no value in the day before.
        init?(series: HealthSeries, at time: TimeInterval) {
            let day: TimeInterval = 24 * 60 * 60
            guard let level = series.latest(in: series.window(after: time - day, through: time)) else {
                return nil
            }
            let earlier = series.latest(in: series.window(after: time - 2 * day, through: time - day))
            self.init(level: level, twentyFourHourChange: earlier.map { level - $0 })
        }
    }
}
