import Foundation
import HealthService

extension TrainingExample {
    // The main sleep's stages read from the same night the sleep's hours do (HealthLevels.mainSleep),
    // so every sleep feature speaks of one night. Bedtime and wake time against the person's own
    // usual rather than the clock: a late night is late for this person, and a clock time would need
    // a circle (midnight sits between 23:00 and 01:00). The usual is the median, over the 30 days
    // before, of each day's night: the main sleep read at noon on the person's clock, by when anyone
    // has woken, each moved by whole days and read on the clock of the person's time zone, so a
    // change to or from summer time doesn't make every night look an hour off. The night compared
    // with it is the hour's day's, read the same way, so only from noon on: before noon a night
    // still under way would be missing on the very mornings the person slept late. The breathing
    // disturbances, recorded as the night ends, are the noon night's too. Rejected: the main sleep
    // each day's hour would have read (at 08:00 only the nights of mornings the person woke before
    // 08:00, so the usual leaned early, and whether an hour had an answer turned on when the person
    // woke), the stages as shares of the night (a short night of mostly deep sleep reads as a good
    // one), the night's start and end on the clock, and a mean for the usual (one night out moves
    // it).
    /// The person's main sleep before an hour in detail: its time in bed, its stages, when it began
    /// and ended against when it usually does, and the breathing disturbances during sleep.
    ///
    /// The main sleep is the one ``HealthFeatures/sleepHours`` reads. Each is `nil` when Health holds
    /// nothing for it.
    public struct HealthSleepFeatures: Hashable, Sendable {
        /// The hours in bed: from the main sleep's start to its end, joined by the in-bed records
        /// that overlap or touch it; `nil` without a main sleep.
        public let timeInBedHours: Double?
        /// The hours of deep sleep in the main sleep; `nil` without a main sleep or when no record
        /// of a stage (deep, REM or awake) falls in it, as a source that doesn't tell stages apart
        /// records none.
        public let deepSleepHours: Double?
        /// How many hours more deep sleep the night of the hour's day held than the person's usual,
        /// negative when less, from noon on the person's clock: the night is the main sleep read at
        /// noon, and the usual ``usualDeepSleepHours``; `nil` before noon, without the night's stages
        /// or without a usual.
        public let deepSleepFromUsual: Double?
        /// The person's usual deep sleep, from noon on the person's clock: the median of the deep
        /// sleep of the nights that recorded stages among the ``HealthBaselines/days`` days before,
        /// each the main sleep read at that day's noon; `nil` before noon or with fewer than
        /// ``HealthBaselines/fewestDays`` such nights.
        public let usualDeepSleepHours: Double?
        /// The hours of REM sleep in the main sleep, `nil` as ``deepSleepHours`` is.
        public let remSleepHours: Double?
        /// The hours awake within the main sleep, its interruptions, `nil` as ``deepSleepHours`` is.
        public let awakeHours: Double?
        /// How many hours after the person's usual bedtime the night of the hour's day began, negative
        /// when earlier, from noon on the person's clock: the night is the main sleep read at noon,
        /// and the usual the median of the ``HealthBaselines/days`` days before's, each read at that
        /// day's noon; `nil` before noon, without the night, or without a usual
        /// (``HealthBaselines/fewestDays`` nights).
        public let bedtimeFromUsual: Double?
        /// How many hours after the person's usual wake time the night of the hour's day ended,
        /// negative when earlier, `nil` as ``bedtimeFromUsual`` is.
        public let wakeTimeFromUsual: Double?
        /// The breathing disturbances during sleep, a count each hour asleep, against the usual, from
        /// noon on the person's clock: the latest recorded in the 24 hours up to noon; `nil` before
        /// noon or without one.
        public let breathingDisturbances: HealthValueFeatures?

        /// The sleep's features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - timeInBedHours: The hours in bed.
        ///   - deepSleepHours: The hours of deep sleep.
        ///   - deepSleepFromUsual: The hours of deep sleep more than the usual.
        ///   - usualDeepSleepHours: The usual hours of deep sleep.
        ///   - remSleepHours: The hours of REM sleep.
        ///   - awakeHours: The hours awake within the night.
        ///   - bedtimeFromUsual: The hours the night began after the usual bedtime.
        ///   - wakeTimeFromUsual: The hours the night ended after the usual wake time.
        ///   - breathingDisturbances: The breathing disturbances and how they compare with the usual.
        public init(
            timeInBedHours: Double? = nil,
            deepSleepHours: Double? = nil,
            deepSleepFromUsual: Double? = nil,
            usualDeepSleepHours: Double? = nil,
            remSleepHours: Double? = nil,
            awakeHours: Double? = nil,
            bedtimeFromUsual: Double? = nil,
            wakeTimeFromUsual: Double? = nil,
            breathingDisturbances: HealthValueFeatures? = nil
        ) {
            self.timeInBedHours = timeInBedHours
            self.deepSleepHours = deepSleepHours
            self.deepSleepFromUsual = deepSleepFromUsual
            self.usualDeepSleepHours = usualDeepSleepHours
            self.remSleepHours = remSleepHours
            self.awakeHours = awakeHours
            self.bedtimeFromUsual = bedtimeFromUsual
            self.wakeTimeFromUsual = wakeTimeFromUsual
            self.breathingDisturbances = breathingDisturbances
        }

        /// The features `levels` gives at `time`, the night of its day and the usual read at noon on
        /// `calendar`'s clock, and the breathing against `baselines`.
        ///
        /// - Complexity: O(*d* *k* log *k*) for the *d* days the usual reads and the *k* sleep
        ///   records around each.
        init(levels: HealthLevels, at time: TimeInterval, baselines: HealthBaselines, in calendar: Calendar) {
            let hour = HourlyLevels.secondsPerHour
            let night = levels.mainSleep(at: time)
            let stages = night.map { levels.stages(of: $0, endedBy: time) }
            func hours(_ duration: KeyPath<SleepStages, TimeInterval>) -> Double? {
                stages.flatMap { $0.isStaged ? $0[keyPath: duration] / hour : nil }
            }
            let timeInBed = night.map { levels[.sleepInBed].coveredDuration(joining: $0.start ... $0.end, endedBy: time) / hour }
            guard let noon = calendar.noon(daysBefore: 0, theDayOf: time), noon <= time else {
                self.init(timeInBedHours: timeInBed, deepSleepHours: hours(\.deep), remSleepHours: hours(\.rem), awakeHours: hours(\.awake))
                return
            }
            let noonNight = levels.mainSleep(at: noon)
            let noonStages = noonNight.map { levels.stages(of: $0, endedBy: noon) }
            let noonDeep = noonStages.flatMap { $0.isStaged ? $0.deep / hour : nil }
            let usual = Self.usualNight(levels: levels, at: time, in: calendar)
            let usualDeep = usual.deepSleep.map { $0 / hour }
            func fromUsual(_ moment: TimeInterval?, _ usualMoment: TimeInterval?) -> Double? {
                guard let moment, let usualMoment else { return nil }
                return (calendar.clockTime(of: moment) - usualMoment) / hour
            }
            let breathing = levels[.sleepingBreathingDisturbances]
            self.init(
                timeInBedHours: timeInBed,
                deepSleepHours: hours(\.deep),
                deepSleepFromUsual: noonDeep.flatMap { deep in usualDeep.map { deep - $0 } },
                usualDeepSleepHours: usualDeep,
                remSleepHours: hours(\.rem),
                awakeHours: hours(\.awake),
                bedtimeFromUsual: fromUsual(noonNight?.start, usual.start),
                wakeTimeFromUsual: fromUsual(noonNight?.end, usual.end),
                breathingDisturbances: HealthValueFeatures(
                    breathing.latest(in: breathing.window(after: noon - Self.day, through: noon)),
                    usual: baselines.sleepingBreathingDisturbances
                )
            )
        }

        /// The seconds in a day.
        private static let day: TimeInterval = 24 * 60 * 60

        // The deep sleep's usual is read here, beside the bedtime's, rather than in HealthBaselines:
        // both read the same 30 main sleeps, which finding twice would double the work an hour.
        /// The person's usual bedtime, wake time and deep sleep before `time`'s day, the times on
        /// `calendar`'s clock and moved to `time`'s day: the medians of the main sleep read at noon
        /// on each of the ``HealthBaselines/days`` days before (the deep sleep's of those that
        /// recorded stages), each `nil` with fewer than ``HealthBaselines/fewestDays``.
        private static func usualNight(levels: HealthLevels, at time: TimeInterval, in calendar: Calendar) -> UsualNight {
            // Without sleep no past night answers, and working out 30 noons on the calendar for each
            // hour costs as much as with it.
            guard !levels[.sleep].isEmpty else { return UsualNight(start: nil, end: nil, deepSleep: nil) }
            let nights = (1 ... HealthBaselines.days).compactMap { days -> PastNight? in
                guard let noon = calendar.noon(daysBefore: days, theDayOf: time) else { return nil }
                return levels.mainSleep(at: noon).map { PastNight(night: $0, noon: noon, shift: Double(days) * day) }
            }
            func deepSleep(_ past: PastNight) -> TimeInterval? {
                let stages = levels.stages(of: past.night, endedBy: past.noon)
                return stages.isStaged ? stages.deep : nil
            }
            return UsualNight(
                start: HealthBaselines.median(nights.map { calendar.clockTime(of: $0.night.start) + $0.shift }),
                end: HealthBaselines.median(nights.map { calendar.clockTime(of: $0.night.end) + $0.shift }),
                deepSleep: HealthBaselines.median(nights.compactMap(deepSleep))
            )
        }
    }
}

/// One of the nights a usual is read from: the main sleep read at noon of a day before the hour's,
/// that noon, and how far the day is from the hour's, in seconds.
private struct PastNight {
    /// The main sleep read at `noon`.
    let night: SleepSession
    /// Noon of the day, in seconds since 1970.
    let noon: TimeInterval
    /// The days between the day and the hour's, in seconds.
    let shift: TimeInterval
}

/// The person's usual bedtime and wake time, each on the clock of their time zone, and their usual
/// deep sleep, in seconds.
private struct UsualNight {
    /// The usual bedtime, or `nil` without enough nights.
    let start: TimeInterval?
    /// The usual wake time, or `nil` without enough nights.
    let end: TimeInterval?
    /// The usual deep sleep, or `nil` without enough nights that recorded stages.
    let deepSleep: TimeInterval?
}

/// How long one night's records of each stage cover within it.
private struct SleepStages {
    /// The deep sleep, in seconds.
    let deep: TimeInterval
    /// The REM sleep, in seconds.
    let rem: TimeInterval
    /// The time awake, in seconds.
    let awake: TimeInterval
    /// Whether any record of a stage falls in the night: a source that doesn't tell stages apart
    /// records none.
    let isStaged: Bool
}

extension HealthLevels {
    /// The stages of `night` among the records that ended by `time`.
    fileprivate func stages(of night: SleepSession, endedBy time: TimeInterval) -> SleepStages {
        let span = night.start ... night.end
        let deep = self[.deepSleep].coveredDuration(of: span, endedBy: time)
        let rem = self[.remSleep].coveredDuration(of: span, endedBy: time)
        let awake = self[.sleepAwake].coveredDuration(of: span, endedBy: time)
        return SleepStages(deep: deep ?? 0, rem: rem ?? 0, awake: awake ?? 0, isStaged: deep != nil || rem != nil || awake != nil)
    }
}

extension Calendar {
    /// `time`, in seconds since 1970, as this calendar's time zone's clock reads it: its offset from
    /// GMT then added.
    fileprivate func clockTime(of time: TimeInterval) -> TimeInterval {
        time + Double(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: time)))
    }

    /// Noon on this calendar's clock of the day `days` days before `time`'s, in seconds since
    /// 1970, or `nil` when the calendar can't name it.
    fileprivate func noon(daysBefore days: Int, theDayOf time: TimeInterval) -> TimeInterval? {
        date(byAdding: .day, value: -days, to: startOfDay(for: Date(timeIntervalSince1970: time)))
            .flatMap { date(bySettingHour: 12, minute: 0, second: 0, of: $0) }?
            .timeIntervalSince1970
    }
}
