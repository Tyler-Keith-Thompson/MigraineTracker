// Property tests against a naive reference: every Health feature of every example by a scan of
// every sample, the sleep's sessions by merging the records begun by the hour in order of their
// starts and its overlaps by testing each piece between two boundaries, the usual bedtime and deep
// sleep by building the main sleep at noon of each of the 30 days before, the logs kept by counting
// each of the 7 days before's samples, and the periods by comparing each flow start with all the
// others. Each test is self-contained; see
// TrainingSetHealthTests.swift for the hand-worked cases.

import BarometerService
import Foundation
import Generators
import HealthService
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
import TrainingSetModule

@Suite
struct TrainingSetHealthPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    //
    // Whole numbers of seconds and whole values, so the sums come out exact in either order and the
    // reference's features equal the training set's.
    @Test(.tags(.randomized))
    func theHealthFeaturesAreAScanOfEverySampleKnownByTheHour() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 60, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            var zone = Calendar(identifier: .gregorian)
            zone.timeZone = generator.bernoulli(0.5) ? .gmt : TimeZone(identifier: "America/Chicago") ?? .gmt
            let calendar = zone
            let entries = (0 ..< 72).map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                ))
            }
            let hours = midnight ..< midnight.addingTimeInterval(72 * 3_600)
            var samples: [HealthDataType: [HealthSample]] = [:]
            // The kinds read over weeks reach back that far; the sleep and its stages a month and more,
            // often enough that the usual bedtime and deep sleep have their nights.
            let longKinds: Set<HealthDataType> = [.menstrualFlow, .bodyMass, .vo2Max, .ovulationTestResult, .contraceptive, .pregnancy, .lactation]
            let nightKinds: Set<HealthDataType> = [.sleep, .deepSleep, .remSleep, .sleepAwake]
            // The logs kept by hand reach the week before, so a log is now kept and now not.
            let logKinds: Set<HealthDataType> = [
                .water, .dietaryEnergy, .dietarySugar, .dietarySodium, .dietaryCarbohydrates, .dietaryProtein, .dietaryFat
            ]
            for type in HealthDataType.allCases {
                let daysBack = longKinds.contains(type) ? 70 : nightKinds.contains(type) ? 40 : logKinds.contains(type) ? 10 : 3
                let span = -daysBack * 86_400 ... 4 * 86_400
                samples[type] = (0 ..< generator.integer(in: nightKinds.contains(type) ? 0 ... 150 : 0 ... 30)).map { _ in
                    let start = midnight.addingTimeInterval(TimeInterval(generator.integer(in: span) / 600 * 600))
                    let length = TimeInterval(generator.integer(in: 0 ... 36) * 600)
                    // Now and then a damaged one: ending before it starts, or not a number.
                    let end = generator.bernoulli(0.03) ? start.addingTimeInterval(-600) : start.addingTimeInterval(length)
                    let value = generator.bernoulli(0.03) ? Double.nan : Double(generator.integer(in: 0 ... 9))
                    return HealthSample(start: start, end: end, value: value)
                }
            }
            // Each State of Mind log carries each group half the time; drawn after the samples.
            samples[.stateOfMind] = (samples[.stateOfMind] ?? []).map { sample in
                let groups = StateOfMindGroup.allCases.filter { _ in generator.bernoulli(0.5) }
                return HealthSample(start: sample.start, end: sample.end, value: sample.value, stateOfMindGroups: Set(groups))
            }
            let health = samples

            let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours, calendar: calendar, health: HealthSamples(health))

            #expect(sut.examples.count == 72)
            for example in sut.examples {
                let expected = Self.reference(health, at: example.hour, in: calendar)
                #expect(example.features.health == expected, "seed \(seed), hour \(example.hour)")
            }
        }
    }

    @Test(.tags(.randomized))
    func withEveryHealthKindEmptyTheExamplesAreThePressuresAlone() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            var readings: [PressureReading] = []
            for hour in -30 ... 48 where generator.bernoulli(0.8) {
                readings.append(PressureReading(
                    pressure: Measurement(value: generator.uniform(in: 980.0 ..< 1_040.0), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600 - Double(generator.integer(in: 0 ... 40)) * 60),
                    source: generator.bernoulli(0.7) ? .weather : .barometer,
                    conditions: generator.bernoulli(0.5)
                        ? WeatherConditions(temperature: Measurement(value: generator.uniform(in: -10.0 ..< 30.0), unit: .celsius))
                        : WeatherConditions()
                ))
            }
            let entries = readings.map(PressureHistoryEntry.reading)
            let starts = (0 ..< generator.integer(in: 0 ... 4)).map { _ in
                midnight.addingTimeInterval(Double(generator.integer(in: 0 ... 48 * 3_600)))
            }
            let hours = midnight ..< midnight.addingTimeInterval(48 * 3_600)
            let empty = HealthSamples(Dictionary(uniqueKeysWithValues: HealthDataType.allCases.map { ($0, [HealthSample]()) }))
            let expected = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours)

            let actual = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours, health: empty)

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // MARK: - The reference

    private static let day: TimeInterval = 86_400

    private static func reference(
        _ samples: [HealthDataType: [HealthSample]],
        at date: Date,
        in calendar: Calendar
    ) -> TrainingExample.HealthFeatures {
        let hour = date.timeIntervalSince1970
        let measured: Set<HealthDataType> = [
            .sleep, .heartRateVariability, .restingHeartRate, .respiratoryRate, .oxygenSaturation, .wristTemperature, .steps,
            .exerciseTime, .environmentalAudioExposure, .timeInDaylight, .caffeine, .alcoholicBeverages, .water, .sleepInBed,
            .sleepAwake, .deepSleep, .remSleep, .sleepingBreathingDisturbances, .dietaryEnergy, .dietarySugar, .dietarySodium,
            .dietaryCarbohydrates, .dietaryProtein, .dietaryFat, .bloodPressureSystolic, .bloodPressureDiastolic, .bloodGlucose,
            .bodyTemperature, .walkingHeartRateAverage, .heartRate, .highHeartRateEvent, .vo2Max, .physicalEffort, .standTime,
            .activeEnergy, .bodyMass, .mindfulSession, .headphoneAudioExposure, .uvExposure
        ]
        func valid(_ type: HealthDataType) -> [HealthSample] {
            (samples[type] ?? []).filter { $0.value.isFinite && $0.end >= $0.start }
        }
        func moment(_ sample: HealthSample, _ type: HealthDataType) -> TimeInterval {
            (measured.contains(type) ? sample.end : sample.start).timeIntervalSince1970
        }
        func within(_ type: HealthDataType, after lower: TimeInterval, through upper: TimeInterval) -> [HealthSample] {
            valid(type).filter { moment($0, type) > lower && moment($0, type) <= upper }
        }
        func lowestOfLatest(_ found: [HealthSample], _ type: HealthDataType) -> Double? {
            guard let latest = found.map({ moment($0, type) }).max() else { return nil }
            return found.filter { moment($0, type) == latest }.map(\.value).min()
        }
        func sum(_ type: HealthDataType) -> Double? {
            let found = within(type, after: hour - day, through: hour)
            return found.isEmpty ? nil : found.reduce(0) { $0 + $1.value }
        }
        func level(_ type: HealthDataType) -> TrainingExample.HealthLevelFeatures? {
            guard let level = lowestOfLatest(within(type, after: hour - day, through: hour), type) else { return nil }
            let earlier = lowestOfLatest(within(type, after: hour - 2 * day, through: hour - day), type)
            return TrainingExample.HealthLevelFeatures(level: level, twentyFourHourChange: earlier.map { level - $0 })
        }
        func count(_ type: HealthDataType) -> Int? {
            let found = within(type, after: hour - day, through: hour)
            return found.isEmpty ? nil : found.count
        }
        func count(_ types: [HealthDataType]) -> Int? {
            let total = types.map { within($0, after: hour - day, through: hour).count }.reduce(0, +)
            return total == 0 ? nil : total
        }
        func latest(_ type: HealthDataType, days: Double = 1) -> Double? {
            lowestOfLatest(within(type, after: hour - days * day, through: hour), type)
        }
        func mean(_ type: HealthDataType) -> Double? {
            let found = within(type, after: hour - day, through: hour)
            return found.isEmpty ? nil : found.reduce(0) { $0 + $1.value } / Double(found.count)
        }
        func highest(_ type: HealthDataType) -> Double? {
            within(type, after: hour - day, through: hour).map(\.value).max()
        }
        func lowest(_ type: HealthDataType) -> Double? {
            within(type, after: hour - day, through: hour).map(\.value).min()
        }
        // The baselines read 30 days a kind; these kinds reach 3 days back here, so they have none.
        func noUsual(_ value: Double?) -> TrainingExample.HealthValueFeatures? {
            value.map { TrainingExample.HealthValueFeatures(value: $0, fromUsual: nil) }
        }
        // The logs kept by hand reach 10 days back, so they may have one: the median of the sums of
        // the 24-hour spans ending 1 to 30 days before the hour that hold any, from 7 of them.
        func usual(_ type: HealthDataType) -> Double? {
            let sums = (1 ... 30).compactMap { back -> Double? in
                let found = within(type, after: hour - Double(back + 1) * day, through: hour - Double(back) * day)
                return found.isEmpty ? nil : found.reduce(0) { $0 + $1.value }
            }.sorted()
            guard sums.count >= 7 else { return nil }
            return sums.count % 2 == 0 ? (sums[sums.count / 2 - 1] + sums[sums.count / 2]) / 2 : sums[sums.count / 2]
        }
        func againstUsual(_ type: HealthDataType) -> TrainingExample.HealthValueFeatures? {
            sum(type).map { value in TrainingExample.HealthValueFeatures(value: value, fromUsual: usual(type).map { value - $0 }) }
        }
        func under(_ type: HealthDataType) -> Bool? {
            guard let end = valid(type).filter({ $0.start.timeIntervalSince1970 <= hour }).map(\.end.timeIntervalSince1970).max(),
                  end > hour - 60 * day else { return nil }
            return end >= hour
        }
        let audio = within(.environmentalAudioExposure, after: hour - day, through: hour)
        let flowStarts = Set(valid(.menstrualFlow).filter { $0.value > 0 }.map(\.start.timeIntervalSince1970))
        let periodStarts = flowStarts.filter { start in !flowStarts.contains { $0 < start && $0 >= start - 2 * day } }
        let daysSince = periodStarts.filter { $0 <= hour }.max().map { (hour - $0) / day }.flatMap { $0 <= 60 ? $0 : nil }
        let dayStart = calendar.startOfDay(for: date).timeIntervalSince1970
        let today = valid(.menstrualFlow).filter { $0.start.timeIntervalSince1970 >= dayStart && $0.start.timeIntervalSince1970 <= hour }
        let tracked = valid(.menstrualFlow).contains {
            $0.start.timeIntervalSince1970 > dayStart - 60 * day && $0.start.timeIntervalSince1970 < dayStart
        }
        let flowToday: Bool? = tracked ? today.contains { $0.value > 0 } : nil
        let tests = valid(.ovulationTestResult)
        let tracksTests = tests.contains { $0.start.timeIntervalSince1970 > hour - 62 * day && $0.start.timeIntervalSince1970 <= hour - 2 * day }
        let positive = within(.ovulationTestResult, after: hour - 2 * day, through: hour).contains { $0.value > 0 }
        let massBefore = lowestOfLatest(within(.bodyMass, after: hour - 60 * day, through: hour - 30 * day), .bodyMass)
        let foodKinds: [HealthDataType] = [.dietaryEnergy, .dietarySugar, .dietarySodium, .dietaryCarbohydrates, .dietaryProtein, .dietaryFat]
        // A log kept: a sample counted on at least 5 of the 7 days before the hour's day.
        func keeps(_ types: [HealthDataType]) -> Bool {
            let days = (1 ... 7).filter { back in
                let start = calendar.date(byAdding: .day, value: -back, to: Date(timeIntervalSince1970: dayStart)) ?? .distantPast
                let end = calendar.date(byAdding: .day, value: 1, to: start) ?? .distantPast
                return types.contains { type in
                    valid(type).contains { moment($0, type) >= start.timeIntervalSince1970 && moment($0, type) < end.timeIntervalSince1970 }
                }
            }
            return days.count >= 5
        }
        let lastFood = foodKinds.flatMap { within($0, after: hour - 2 * day, through: hour) }.map(\.end.timeIntervalSince1970).max()
        let hoursSinceFood = keeps(foodKinds) ? lastFood.map { (hour - $0) / 3_600 } ?? 48 : nil
        let moodLogs = within(.stateOfMind, after: hour - day, through: hour)
        func moods(_ group: StateOfMindGroup) -> Int? {
            moodLogs.isEmpty ? nil : moodLogs.filter { $0.stateOfMindGroups.contains(group) }.count
        }
        let symptomKinds: [HealthDataType] = [
            .nausea, .dizziness, .fatigue, .appetiteChanges, .moodChanges, .runnyNose, .sinusCongestion, .soreThroat, .coughing, .wheezing,
            .shortnessOfBreath, .lossOfSmell, .lossOfTaste, .fever, .chills, .abdominalCramps, .bloating, .constipation, .diarrhea, .vomiting,
            .heartburn, .skippedHeartbeat, .rapidPoundingOrFlutteringHeartbeat, .chestTightnessOrPain, .fainting, .lowerBackPain,
            .generalizedBodyAche, .hotFlashes, .nightSweats, .breastPain, .pelvicPain, .acne, .vaginalDryness, .hairLoss, .drySkin,
            .bladderIncontinence, .sleepChanges, .memoryLapse
        ]
        let glucoseRange = highest(.bloodGlucose).flatMap { high in lowest(.bloodGlucose).map { high - $0 } }
        return TrainingExample.HealthFeatures(
            sleepHours: referenceSleep(valid(.sleep), at: hour),
            heartRateVariability: level(.heartRateVariability),
            restingHeartRate: level(.restingHeartRate),
            respiratoryRate: level(.respiratoryRate),
            oxygenSaturation: level(.oxygenSaturation),
            wristTemperature: level(.wristTemperature),
            steps: sum(.steps),
            exerciseMinutes: sum(.exerciseTime),
            environmentalAudioExposure: audio.isEmpty ? nil : audio.reduce(0) { $0 + $1.value } / Double(audio.count),
            daylightMinutes: sum(.timeInDaylight),
            caffeine: sum(.caffeine),
            alcoholicBeverages: sum(.alcoholicBeverages),
            water: keeps([.water]) ? sum(.water) ?? 0 : nil,
            menstrualFlowToday: flowToday,
            daysSincePeriodStarted: daysSince,
            stateOfMindValence: lowestOfLatest(within(.stateOfMind, after: hour - day, through: hour), .stateOfMind),
            nausea: count(.nausea),
            dizziness: count(.dizziness),
            fatigue: count(.fatigue),
            appetiteChanges: count(.appetiteChanges),
            moodChanges: count(.moodChanges),
            baselines: TrainingExample.HealthBaselines(
                dietaryEnergy: usual(.dietaryEnergy),
                dietarySugar: usual(.dietarySugar),
                dietarySodium: usual(.dietarySodium),
                dietaryCarbohydrates: usual(.dietaryCarbohydrates),
                dietaryProtein: usual(.dietaryProtein),
                dietaryFat: usual(.dietaryFat),
                water: usual(.water)
            ),
            sleep: referenceSleepDetail(samples, valid: valid, at: hour, in: calendar, breathing: { noon in
                noUsual(lowestOfLatest(within(.sleepingBreathingDisturbances, after: noon - day, through: noon), .sleepingBreathingDisturbances))
            }),
            symptoms: TrainingExample.HealthSymptomFeatures(
                respiratory: count([
                    .runnyNose, .sinusCongestion, .soreThroat, .coughing, .wheezing, .shortnessOfBreath, .lossOfSmell, .lossOfTaste, .fever, .chills
                ]),
                digestive: count([.abdominalCramps, .bloating, .constipation, .diarrhea, .vomiting, .heartburn]),
                cardiac: count([.skippedHeartbeat, .rapidPoundingOrFlutteringHeartbeat, .chestTightnessOrPain, .fainting]),
                pain: count([.lowerBackPain, .generalizedBodyAche]),
                hormonal: count([
                    .hotFlashes, .nightSweats, .breastPain, .pelvicPain, .acne, .vaginalDryness, .hairLoss, .drySkin, .bladderIncontinence
                ]),
                other: count([.sleepChanges, .memoryLapse]),
                keepsTrack: symptomKinds.contains { !within($0, after: hour - 61 * day, through: hour - day).isEmpty }
            ),
            cycle: TrainingExample.HealthCycleFeatures(
                ovulationTestPositive: tracksTests ? positive : nil,
                cervicalMucusQuality: latest(.cervicalMucusQuality),
                intermenstrualBleeding: count(.intermenstrualBleeding),
                contraceptive: under(.contraceptive),
                pregnant: under(.pregnancy),
                lactating: under(.lactation),
                sexualActivity: count(.sexualActivity)
            ),
            diet: TrainingExample.HealthDietFeatures(
                energy: againstUsual(.dietaryEnergy),
                sugar: againstUsual(.dietarySugar),
                sodium: againstUsual(.dietarySodium),
                carbohydrates: againstUsual(.dietaryCarbohydrates),
                protein: againstUsual(.dietaryProtein),
                fat: againstUsual(.dietaryFat),
                hoursSinceFood: hoursSinceFood
            ),
            vitals: TrainingExample.HealthVitalFeatures(
                systolicBloodPressure: noUsual(latest(.bloodPressureSystolic)),
                diastolicBloodPressure: noUsual(latest(.bloodPressureDiastolic)),
                bloodGlucose: latest(.bloodGlucose),
                bloodGlucoseRange: glucoseRange,
                bodyTemperature: latest(.bodyTemperature),
                walkingHeartRate: latest(.walkingHeartRateAverage),
                highestHeartRate: highest(.heartRate),
                highHeartRateEvents: count(.highHeartRateEvent),
                vo2Max: latest(.vo2Max, days: 30),
                physicalEffort: mean(.physicalEffort),
                standMinutes: sum(.standTime),
                activeEnergy: sum(.activeEnergy),
                bodyMassChange: latest(.bodyMass, days: 30).flatMap { now in massBefore.map { now - $0 } }
            ),
            mind: TrainingExample.HealthMindFeatures(
                mindfulMinutes: sum(.mindfulSession),
                tense: moods(.tense),
                irritable: moods(.irritable),
                low: moods(.low),
                relaxed: moods(.relaxed),
                aboutWork: moods(.aboutWork),
                aboutHealth: moods(.aboutHealth),
                headphoneAudioExposure: mean(.headphoneAudioExposure)
            ),
            uvIndex: highest(.uvExposure)
        )
    }

    /// The main sleep's detail at `hour`: its stages clipped to it, its time in bed joined by the
    /// in-bed records that touch it, and its start and end against the median of the main sleeps of
    /// the 30 days before on the clock of `calendar`'s time zone, from 7 of them.
    private static func referenceSleepDetail(
        _ samples: [HealthDataType: [HealthSample]],
        valid: (HealthDataType) -> [HealthSample],
        at hour: TimeInterval,
        in calendar: Calendar,
        breathing: (TimeInterval) -> TrainingExample.HealthValueFeatures?
    ) -> TrainingExample.HealthSleepFeatures {
        func clock(_ time: TimeInterval) -> TimeInterval {
            time + Double(calendar.timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: time)))
        }
        func median(_ values: [Double]) -> Double? {
            guard values.count >= 7 else { return nil }
            let sorted = values.sorted()
            return sorted.count % 2 == 0 ? (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2 : sorted[sorted.count / 2]
        }
        // Noon on the clock of the day `days` before the hour's.
        func noon(_ days: Int) -> TimeInterval {
            var parts = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: hour))
            parts.day = (parts.day ?? 0) - days
            parts.hour = 12
            return calendar.date(from: parts)?.timeIntervalSince1970 ?? .nan
        }
        func touching(_ type: HealthDataType, _ night: ReferenceNight, by time: TimeInterval) -> [(start: TimeInterval, end: TimeInterval)] {
            valid(type)
                .map { (start: $0.start.timeIntervalSince1970, end: $0.end.timeIntervalSince1970) }
                .filter { $0.end <= time && $0.end >= night.start && $0.start <= night.end }
        }
        func stages(_ night: ReferenceNight, by time: TimeInterval) -> [TimeInterval?] {
            [HealthDataType.deepSleep, .remSleep, .sleepAwake].map { type in
                let found = touching(type, night, by: time).map { (start: max($0.start, night.start), end: min($0.end, night.end)) }
                return found.isEmpty ? nil : covered(found)
            }
        }
        func deep(_ night: ReferenceNight, by time: TimeInterval) -> TimeInterval? {
            let found = stages(night, by: time)
            return found.contains { $0 != nil } ? found[0] ?? 0 : nil
        }
        let asleep = valid(.sleep)
        let stagesNow = referenceSession(asleep, at: hour).map { (night: $0, stages: stages($0, by: hour)) }
        let staged = stagesNow?.stages.contains { $0 != nil } ?? false
        let timeInBed = stagesNow.map { covered([(start: $0.night.start, end: $0.night.end)] + touching(.sleepInBed, $0.night, by: hour)) / 3_600 }
        let deepNow = staged ? (stagesNow?.stages[0] ?? 0) / 3_600 : nil
        let remNow = staged ? (stagesNow?.stages[1] ?? 0) / 3_600 : nil
        let awakeNow = staged ? (stagesNow?.stages[2] ?? 0) / 3_600 : nil
        let today = noon(0)
        guard today <= hour else {
            return TrainingExample.HealthSleepFeatures(
                timeInBedHours: timeInBed, deepSleepHours: deepNow, remSleepHours: remNow, awakeHours: awakeNow
            )
        }
        let nights = (1 ... 30).compactMap { days -> ReferencePastNight? in
            let past = noon(days)
            return referenceSession(asleep, at: past).map { ReferencePastNight(night: $0, noon: past, shift: Double(days) * day) }
        }
        let usualStart = median(nights.map { clock($0.night.start) + $0.shift })
        let usualEnd = median(nights.map { clock($0.night.end) + $0.shift })
        let usualDeep = median(nights.compactMap { deep($0.night, by: $0.noon) }).map { $0 / 3_600 }
        let night = referenceSession(asleep, at: today)
        let nightDeep = night.flatMap { deep($0, by: today) }.map { $0 / 3_600 }
        return TrainingExample.HealthSleepFeatures(
            timeInBedHours: timeInBed,
            deepSleepHours: deepNow,
            deepSleepFromUsual: nightDeep.flatMap { deep in usualDeep.map { deep - $0 } },
            usualDeepSleepHours: usualDeep,
            remSleepHours: remNow,
            awakeHours: awakeNow,
            bedtimeFromUsual: night.flatMap { night in usualStart.map { (clock(night.start) - $0) / 3_600 } },
            wakeTimeFromUsual: night.flatMap { night in usualEnd.map { (clock(night.end) - $0) / 3_600 } },
            breathingDisturbances: breathing(today)
        )
    }

    /// The hours of the longest session of `asleep` over by `hour` that ended in the 18 hours up to
    /// it: the records begun by `hour` in order of their starts, each joining the session before it
    /// when it starts less than 2 hours after that session's latest end; a session is over when
    /// every record of it ended by `hour`.
    private static func referenceSleep(_ asleep: [HealthSample], at hour: TimeInterval) -> Double? {
        referenceSession(asleep, at: hour).map { $0.asleep / 3_600 }
    }

    /// The session ``referenceSleep(_:at:)`` reads: its earliest start, its latest end and the
    /// seconds its records cover, the later of two that cover as long.
    private static func referenceSession(_ asleep: [HealthSample], at hour: TimeInterval) -> ReferenceNight? {
        let begun = asleep
            .map { (start: $0.start.timeIntervalSince1970, end: $0.end.timeIntervalSince1970) }
            .filter { $0.start <= hour }
            .sorted { $0.start < $1.start }
        var sessions: [[(start: TimeInterval, end: TimeInterval)]] = []
        for record in begun {
            if let last = sessions.last, let end = last.map(\.end).max(), record.start - end < 2 * 3_600 {
                sessions[sessions.count - 1].append(record)
            } else {
                sessions.append([record])
            }
        }
        let over = sessions.filter { session in
            let end = session.map(\.end).max() ?? .infinity
            return end <= hour && end > hour - 18 * 3_600
        }
        return over.map { ReferenceNight(start: $0.map(\.start).min() ?? hour, end: $0.map(\.end).max() ?? hour, asleep: covered($0)) }
            .max { ($0.asleep, $0.end) < ($1.asleep, $1.end) }
    }

    /// A night a usual reads: the session read at a day's noon, that noon, and the seconds from the
    /// day to the hour's.
    private struct ReferencePastNight {
        let night: ReferenceNight
        let noon: TimeInterval
        let shift: TimeInterval
    }

    /// A session of sleep: its earliest start, its latest end and the seconds its records cover.
    private struct ReferenceNight {
        let start: TimeInterval
        let end: TimeInterval
        let asleep: TimeInterval
    }

    /// How long `spans` cover: each piece between two of their boundaries counts when any of them
    /// covers its middle.
    private static func covered(_ spans: [(start: TimeInterval, end: TimeInterval)]) -> TimeInterval {
        let boundaries = Set(spans.flatMap { [$0.start, $0.end] }).sorted()
        var covered: TimeInterval = 0
        for (from, to) in zip(boundaries, boundaries.dropFirst()) {
            let middle = (from + to) / 2
            if spans.contains(where: { $0.start <= middle && middle <= $0.end }) {
                covered += to - from
            }
        }
        return covered
    }
}
