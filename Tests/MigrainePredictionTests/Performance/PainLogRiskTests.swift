// What the log teaches a model, on made-up people whose migraines follow a headache, the pressure or
// nothing (SyntheticPainLog), with everything else an app could know of them varying beside it
// (UnrelatedFeatures). Seeded, and each figure a mean over 40 people of one cause, as one log of a few
// migraines can say anything, and as a gain where headaches warn of migraines would hide a loss where
// nothing does. Here rather than with the other tests, and run by an optimized build alone: a fit reads
// some 400 numbers an hour, which a debug build takes about twenty times as long over, and fewer
// people would make a mean that says nothing.

import Foundation
import MigrainePrediction
import MigraineTrackerTestSupport
import Testing
import TrainingSetModule

#if DEBUG
private let isOptimized = false
#else
private let isOptimized = true
#endif

private let seeds: ClosedRange<UInt64> = 1 ... 40

// Drawn once for every test, one after another: training sets built side by side wait on one another,
// for the time zone their calendars share, and take longer altogether.
/// The person of each seed, with weather for as long as thirty migraines take.
private let people = Result { try seeds.map { try SyntheticPerson(seed: $0, days: 500) } }

extension OptimizedPredictionTests {
    @Suite("MigrainePrediction: what the log teaches", .serialized, .enabled(if: isOptimized, "Needs an optimized build"), .timeLimit(.minutes(10)))
    struct PainLogRiskTests {
        // How much a headache logged an hour ago adds to the log odds of the risk's median, which its level
        // is read from, against the same hour with nothing logged in the week, from models of 100 days, some
        // 10 migraines. Where a headache often comes some hours before a migraine it raises them, by over
        // half; where it doesn't it moves them little: by 0.15, a risk of 20% reads 22 or 23%. One person's
        // moves by a quarter either way by chance, so the mean of 40 is known to about 0.04. The risk's
        // own mean would rise in either, as it is drawn towards a half by how little is known of headaches.
        @Test("A headache raises the migraine risk where headaches come before migraines, and only there", .tags(.randomized), arguments: [
            (SyntheticPainLog.Cause.headache, 0.5 ... 3.0),
            (.chance, -0.15 ... 0.15),
            (.fallingPressure, -0.15 ... 0.15)
        ])
        func aHeadacheRaisesTheRiskOnlyWhereItComesBeforeMigraines(cause: SyntheticPainLog.Cause, expected: ClosedRange<Double>) async throws {
            @Sendable func lift(_ person: SyntheticPerson) throws -> Double {
                let log = SyntheticPainLog(person, cause: cause)
                let examples = log.examples(to: log.painLog.loggingStart.addingTimeInterval(100 * 24 * 3_600))
                let sut = try BayesianLogisticRegression(fitting: examples)
                let now = Date(timeIntervalSince1970: 1_800_000_000)
                let headache = PainLog.Entry(start: now.addingTimeInterval(-3_600), kind: .headache, isOwnKind: false)
                func logOdds(_ entries: [PainLog.Entry]) -> Double {
                    let log = PainLog(entries: entries, ownKind: .migraine, loggingStart: .distantPast)
                    let median = sut.risk(of: examples[1_000].features.reading(log, now: now), migrainesLogged: 10).median
                    return Foundation.log(median / (1 - median))
                }
                return logOdds([headache]) - logOdds([])
            }

            let lifts = try await withThrowingTaskGroup(of: (UInt64, Double).self) { group in
                for person in try people.get() {
                    group.addTask { (person.seed, try lift(person)) }
                }
                return try await group.reduce(into: [UInt64: Double]()) { $0[$1.0] = $1.1 }
            }
            let actual = seeds.compactMap { lifts[$0] }.reduce(0, +) / Double(seeds.count)

            let bySeed = seeds.map { "\(cause) seed \($0): \(lifts[$0] ?? .nan)" }.joined(separator: "\n")
            #expect(expected.contains(actual), "\(cause): \(actual)\n\(bySeed)")
        }

        // The log loss over the 30 days after the last hour fitted, against a model of the pressure and
        // what follows it alone, fitted to the same hours each at a weight of 1. A hundred and fifty numbers
        // that say nothing of the pain must cost no more than a hundredth, whatever the migraines follow,
        // at the first migraine as at the thirtieth.
        @Test(
            "Reading every feature predicts later days no worse than the pressure alone, whatever the migraines follow",
            .tags(.randomized),
            arguments: SyntheticPainLog.Cause.allCases
        )
        func everyFeaturePredictsLaterDaysNoWorseThanThePressureAlone(cause: SyntheticPainLog.Cause) async throws {
            let counts = [1, 5, 10, 30]
            @Sendable func differences(_ person: SyntheticPerson) throws -> [Double] {
                let log = SyntheticPainLog(person, cause: cause)
                let ends = try counts.map { try #require(log.migraines.dropFirst($0 - 1).first) }
                let loggingStart = log.painLog.loggingStart
                let examples = log.examples(to: ends[ends.count - 1].addingTimeInterval(31 * 24 * 3_600))
                func pressureAlone(_ example: TrainingExample) -> TrainingExample {
                    TrainingExample(
                        hour: example.hour,
                        features: .init(weather: example.features.weather, barometer: nil, forecast: example.features.forecast),
                        label: example.label
                    )
                }
                return try zip(counts, ends).map { count, last in
                    // Two days at least, as a first migraine can come within hours of the logging's start.
                    let end = max(last, loggingStart.addingTimeInterval(48 * 3_600))
                    let trained = examples.filter { $0.hour <= end }
                    let later = examples.filter { $0.hour > end.addingTimeInterval(24 * 3_600) && $0.hour <= end.addingTimeInterval(31 * 24 * 3_600) }
                    func loss(_ model: BayesianLogisticRegression, _ examples: [TrainingExample]) -> Double {
                        examples.reduce(0) { total, example in
                            let probability = model.risk(of: example.features, migrainesLogged: count).probability
                            return total - Foundation.log(example.label ? probability : 1 - probability)
                        } / Double(examples.count)
                    }
                    let every = try BayesianLogisticRegression(fitting: trained)
                    let pressure = try BayesianLogisticRegression(fitting: trained.map(pressureAlone))
                    return loss(every, later) - loss(pressure, later.map(pressureAlone))
                }
            }

            let bySeed = try await withThrowingTaskGroup(of: (UInt64, [Double]).self) { group in
                for person in try people.get() {
                    group.addTask { (person.seed, try differences(person)) }
                }
                return try await group.reduce(into: [UInt64: [Double]]()) { $0[$1.0] = $1.1 }
            }

            for (place, count) in counts.enumerated() {
                let actual = seeds.compactMap { bySeed[$0]?[place] }.reduce(0, +) / Double(seeds.count)
                let each = seeds.map { "\(cause) seed \($0): \(bySeed[$0]?[place] ?? .nan)" }.joined(separator: "\n")
                #expect(actual < 0.01, "\(cause) at \(count) migraines: \(actual)\n\(each)")
            }
        }
    }
}
