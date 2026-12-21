// Property tests against a naive reference: every dose feature of every example by a scan of every
// dose. Each test is self-contained; see TrainingSetMedicationTests.swift for the hand-worked cases.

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
struct TrainingSetMedicationPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    //
    // Doses on whole minutes, many on the hours, so the windows' edges are met exactly; any horizon
    // up to three days, and now and then doses not read at all.
    @Test(.tags(.randomized))
    func theDoseFeaturesAreAScanOfEveryDoseTakenByTheHour() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 60, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let entries = (0 ..< 48).map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                ))
            }
            let hours = midnight ..< midnight.addingTimeInterval(48 * 3_600)
            var doses: [MedicationDose] = []
            for _ in 0 ..< generator.integer(in: 0 ... 40) {
                let minutes = generator.bernoulli(0.5)
                    ? generator.integer(in: -34 * 24 ... 50) * 60
                    : generator.integer(in: -34 * 24 * 60 ... 50 * 60)
                doses.append(MedicationDose(
                    date: midnight.addingTimeInterval(TimeInterval(minutes * 60)),
                    scheduleType: generator.bernoulli(0.5) ? .schedule : .asNeeded
                ))
            }
            let horizonInHours = generator.integer(in: 1 ... 72)
            let taken = generator.bernoulli(0.9) ? doses : nil

            let sut = try TrainingSet(
                entries: entries,
                migraineStarts: [],
                hours: hours,
                horizonInHours: horizonInHours,
                health: HealthSamples(medicationDoses: taken)
            )

            #expect(sut.examples.count == 48)
            for example in sut.examples {
                let expected = Self.reference(taken, at: example.hour, horizonInHours: horizonInHours)
                #expect(example.features.health == expected, "seed \(seed), hour \(example.hour)")
            }
        }
    }

    // MARK: - The reference

    // Doses not read give every feature missing; read, each count is 0 when none fell in it.
    private static func reference(_ doses: [MedicationDose]?, at date: Date, horizonInHours: Int) -> TrainingExample.HealthFeatures {
        guard let doses else { return TrainingExample.HealthFeatures() }
        let hour = date.timeIntervalSince1970
        let day: TimeInterval = 86_400
        let horizon = TimeInterval(horizonInHours) * 3_600
        func times(_ type: MedicationDose.ScheduleType, after lower: TimeInterval, through upper: TimeInterval) -> [TimeInterval] {
            doses.filter { $0.scheduleType == type }
                .map(\.date.timeIntervalSince1970)
                .filter { $0 > lower && $0 <= upper }
        }
        let scheduledDay = times(.schedule, after: hour - day, through: hour)
        let scheduledLatest = times(.schedule, after: hour - 3 * day, through: hour).max()
        let asNeeded = times(.asNeeded, after: hour - horizon - 30 * day, through: hour - horizon)
        return TrainingExample.HealthFeatures(
            scheduledDoses: scheduledDay.count,
            hoursSinceScheduledDose: scheduledLatest.map { (hour - $0) / 3_600 },
            asNeededDoses: asNeeded.count,
            hoursSinceAsNeededDose: asNeeded.max().map { (hour - $0) / 3_600 }
        )
    }
}
