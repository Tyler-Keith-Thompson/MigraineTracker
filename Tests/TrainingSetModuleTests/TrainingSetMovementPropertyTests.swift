// Property test: any hours of movement give the features a naive reference gives, whatever order they
// come in. See TrainingSetMovementTests.swift for hand-worked cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
import WatchMovement

@Suite("TrainingSetModule: movement properties", .timeLimit(.minutes(1)))
struct TrainingSetMovementPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message. Over three days each
    // hour is recorded by a share drawn for each run, now and then twice, and not always worn; the watch
    // app is opened every so many hours, and an hour arrives at the first opening three minutes or more
    // after its end, now and then stamped before it, by a clock set back since. The reference looks each
    // hour up by its date and works every example out from the start.
    @Test("Any hours of movement give the features a naive reference gives, in any order", .tags(.randomized))
    func anyMovementMatchesTheReferenceInAnyOrder() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let share = Double(generator.integer(in: 1 ... 10)) / 10
            var openings: [Double] = [0]
            while let last = openings.last, last < 96 * 3_600 {
                openings.append(last + Double(generator.integer(in: 1 ... 30 * 60)) * 60)
            }
            var movement: [ReceivedMovementHour] = []
            for hour in 0 ..< 72 where generator.bernoulli(share) {
                // The second of two comes from a longer recording, so none ties.
                let first = generator.integer(in: 1 ... 1_800)
                for seconds in generator.bernoulli(0.1) ? [first, first + generator.integer(in: 1 ... 1_800)] : [first * 2] {
                    let end = Double(hour + 1) * 3_600
                    let opening = openings.first { $0 >= end + 180 } ?? end + 180
                    movement.append(ReceivedMovementHour(
                        hour: MovementHour(
                            start: midnight.addingTimeInterval(Double(hour) * 3_600),
                            recordedSeconds: seconds,
                            meanMovement: Double(generator.integer(in: 0 ... 400)) / 4,
                            stillMinutes: generator.integer(in: 0 ... 60),
                            isWorn: generator.bernoulli(0.9)
                        ),
                        receivedAt: midnight.addingTimeInterval(generator.bernoulli(0.05) ? end - 5_400 : opening)
                    ))
                }
            }
            for index in movement.indices.reversed() where index > 0 {
                movement.swapAt(index, generator.integer(in: 0 ... index))
            }
            let weather = (0 ... 72).map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                ))
            }
            let worn = Dictionary(grouping: movement.filter(\.hour.isWorn), by: \.hour.start)
            /// The hour worn that starts at `start`, known at `date`.
            func known(_ start: Date, at date: Date) -> MovementHour? {
                worn[start]?
                    .max { $0.hour.recordedSeconds < $1.hour.recordedSeconds }
                    .flatMap { $0.receivedAt <= date && start.addingTimeInterval(3_600) <= date ? $0.hour : nil }
            }
            func still(_ hour: MovementHour) -> Double {
                min(Double(hour.stillMinutes) * 60 / Double(hour.recordedSeconds), 1)
            }
            func isClose(_ actual: Double?, _ expected: Double?) -> Bool {
                guard let actual, let expected else { return actual == nil && expected == nil }
                return abs(actual - expected) < 1e-9
            }

            let sut = try TrainingSet(
                entries: weather, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(72 * 3_600 + 1), movement: movement
            )

            #expect(sut.examples.count == 73, "seed \(seed)")
            for example in sut.examples {
                let date = example.hour
                let starts = (1 ... 24).map { date.addingTimeInterval(Double(-$0) * 3_600) }
                let day = starts.compactMap { known($0, at: date) }
                let seconds = day.map { Double($0.recordedSeconds) }.reduce(0, +)
                let moved = day.map { $0.meanMovement * Double($0.recordedSeconds) }.reduce(0, +)
                let stillSeconds = day.map { Double($0.stillMinutes) * 60 }.reduce(0, +)
                let pairs = starts.compactMap { start -> (MovementHour, MovementHour)? in
                    guard let now = known(start, at: date), let before = known(start.addingTimeInterval(-86_400), at: date) else { return nil }
                    return (now, before)
                }
                let weights = pairs.map { Double(min($0.0.recordedSeconds, $0.1.recordedSeconds)) }
                let weight = weights.reduce(0, +)
                let movedMore = zip(pairs, weights).map { ($0.0.meanMovement - $0.1.meanMovement) * $1 }.reduce(0, +)
                let stillMore = zip(pairs, weights).map { (still($0.0) - still($0.1)) * $1 }.reduce(0, +)

                let actual = example.features.movement

                #expect(isClose(actual.movement, day.count < 3 ? nil : moved / seconds), "seed \(seed)")
                #expect(isClose(actual.stillShare, day.count < 3 ? nil : min(stillSeconds / seconds, 1)), "seed \(seed)")
                #expect(isClose(actual.movementChange, pairs.count < 3 ? nil : movedMore / weight), "seed \(seed)")
                #expect(isClose(actual.stillShareChange, pairs.count < 3 ? nil : stillMore / weight), "seed \(seed)")
            }
        }
    }
}
