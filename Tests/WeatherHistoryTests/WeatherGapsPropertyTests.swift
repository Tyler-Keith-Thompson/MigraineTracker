import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import WeatherHistory

@Suite(.timeLimit(.minutes(1)))
struct WeatherGapsPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Times fall on
    // quarter hours, so windows and readings sit on hour starts as often as inside hours.
    @Test("The gaps are the window's hours without a reading, grouped as a naive walk groups them", .tags(.randomized))
    func theGapsMatchANaiveWalk() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_206_400)
            let start = midnight.addingTimeInterval(Double(generator.integer(in: 0 ... 40)) * 900)
            let window = DateInterval(start: start, duration: Double(generator.integer(in: 0 ... 200)) * 900)
            let held = (0 ..< generator.integer(in: 0 ... 50)).map { _ in
                midnight.addingTimeInterval(Double(generator.integer(in: -8 ... 300)) * 900)
            }
            let heldHours = Set(held.map { Int(($0.timeIntervalSince1970 / 3_600).rounded(.down)) })
            var hour = Int((window.start.timeIntervalSince1970 / 3_600).rounded(.up))
            var expected: [DateInterval] = []
            while TimeInterval(hour) * 3_600 <= window.end.timeIntervalSince1970 {
                if !heldHours.contains(hour) {
                    let hourStart = Date(timeIntervalSince1970: TimeInterval(hour) * 3_600)
                    if let last = expected.last, last.end == hourStart {
                        expected[expected.count - 1] = DateInterval(start: last.start, end: hourStart.addingTimeInterval(3_600))
                    } else {
                        expected.append(DateInterval(start: hourStart, duration: 3_600))
                    }
                }
                hour += 1
            }

            let actual = WeatherGaps(in: window, holding: held).stretches

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // Same seeding as above. A time is in the gaps when its hour is one of the window's and no
    // reading holds it.
    @Test("A time is in the gaps exactly when its hour is missing", .tags(.randomized))
    func containsMatchesANaiveCheck() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_206_400)
            let start = midnight.addingTimeInterval(Double(generator.integer(in: 0 ... 40)) * 900)
            let window = DateInterval(start: start, duration: Double(generator.integer(in: 0 ... 200)) * 900)
            let held = (0 ..< generator.integer(in: 0 ... 50)).map { _ in
                midnight.addingTimeInterval(Double(generator.integer(in: -8 ... 300)) * 900)
            }
            let probes = (0 ..< 20).map { _ in midnight.addingTimeInterval(Double(generator.integer(in: -3_600 ... 70_000))) }
            let heldHours = Set(held.map { Int(($0.timeIntervalSince1970 / 3_600).rounded(.down)) })
            let firstHour = Int((window.start.timeIntervalSince1970 / 3_600).rounded(.up))
            let lastHour = Int((window.end.timeIntervalSince1970 / 3_600).rounded(.down))
            let expected = probes.map { probe in
                let hour = Int((probe.timeIntervalSince1970 / 3_600).rounded(.down))
                return hour >= firstHour && hour <= lastHour && !heldHours.contains(hour)
            }

            let sut = WeatherGaps(in: window, holding: held)
            let actual = probes.map(sut.contains)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
