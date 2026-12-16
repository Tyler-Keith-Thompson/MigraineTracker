import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import WeatherHistory

@Suite(.timeLimit(.minutes(1)))
struct BackfillPlanPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Windows reach from
    // a year back to now, across the forecast's first hour, with readings held in clusters so gaps
    // come both long and scattered.
    //
    // The naive reference walks the missing hours one at a time, starting a request at the first
    // hour, then at each hour that is a span or more past the request's first, or on the other side
    // of the forecast's first hour; it ends a request at the hour before the next one starts.
    @Test("The plan's requests are the ones a naive walk of the missing hours makes", .tags(.randomized))
    func thePlanMatchesANaiveWalk() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_434_400 + Double(generator.integer(in: 0 ... 86_399)))
            let windowHours = generator.integer(in: 0 ... 9_000)
            let window = DateInterval(start: now.addingTimeInterval(-Double(windowHours) * 3_600), end: now)
            var held: [Date] = []
            for _ in 0 ..< generator.integer(in: 0 ... 20) {
                let clusterStart = generator.integer(in: 0 ... max(0, windowHours))
                for offset in 0 ..< generator.integer(in: 1 ... 3_000) where generator.bernoulli(0.9) {
                    held.append(window.start.addingTimeInterval(Double(clusterStart + offset) * 3_600))
                }
            }
            let gaps = WeatherGaps(in: window, holding: held)
            let todayHour = Int((now.timeIntervalSince1970 / 86_400).rounded(.down)) * 24
            let firstForecastHour = todayHour - 92 * 24
            let span = 92 * 24
            let missing = gaps.stretches.flatMap { stretch in
                Int(stretch.start.timeIntervalSince1970 / 3_600) ..< Int(stretch.end.timeIntervalSince1970 / 3_600)
            }
            var expected: [BackfillRequest] = []
            var first: Int?
            var last = 0
            for hour in missing {
                if let start = first, hour - start >= span || (start < firstForecastHour) != (hour < firstForecastHour) {
                    expected.append(BackfillRequest(
                        interval: DateInterval(
                            start: Date(timeIntervalSince1970: Double(start) * 3_600),
                            end: Date(timeIntervalSince1970: Double(last + 1) * 3_600)
                        ),
                        endpoint: start < firstForecastHour ? .archive : .forecast
                    ))
                    first = nil
                }
                first = first ?? hour
                last = hour
            }
            if let start = first {
                expected.append(BackfillRequest(
                    interval: DateInterval(
                        start: Date(timeIntervalSince1970: Double(start) * 3_600),
                        end: Date(timeIntervalSince1970: Double(last + 1) * 3_600)
                    ),
                    endpoint: start < firstForecastHour ? .archive : .forecast
                ))
            }

            let actual = BackfillPlan(filling: gaps, now: now).requests

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // Same seeding as above. Whatever the gaps, every missing hour is in exactly one request, every
    // request starts and ends on a missing hour, spans no more than 92 days, and goes to the API
    // that holds all its hours.
    @Test("Every missing hour is in one request, each within a span and on one API", .tags(.randomized))
    func everyMissingHourIsInOneFittingRequest() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_434_400 + Double(generator.integer(in: 0 ... 86_399)))
            let windowHours = generator.integer(in: 0 ... 9_000)
            let window = DateInterval(start: now.addingTimeInterval(-Double(windowHours) * 3_600), end: now)
            var held: [Date] = []
            for _ in 0 ..< generator.integer(in: 0 ... 20) {
                let clusterStart = generator.integer(in: 0 ... max(0, windowHours))
                for offset in 0 ..< generator.integer(in: 1 ... 3_000) where generator.bernoulli(0.9) {
                    held.append(window.start.addingTimeInterval(Double(clusterStart + offset) * 3_600))
                }
            }
            let gaps = WeatherGaps(in: window, holding: held)
            let firstForecastHour = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400 - 92 * 86_400)
            let missing = gaps.stretches.flatMap { stretch in
                stride(
                    from: stretch.start.timeIntervalSince1970,
                    to: stretch.end.timeIntervalSince1970,
                    by: 3_600
                ).map(Date.init(timeIntervalSince1970:))
            }

            let actual = BackfillPlan(filling: gaps, now: now).requests

            let covering = missing.map { hour in actual.filter { $0.interval.start <= hour && hour < $0.interval.end }.count }
            #expect(covering.allSatisfy { $0 == 1 }, "seed \(seed)")
            #expect(
                actual.allSatisfy { gaps.contains($0.interval.start) && gaps.contains($0.interval.end.addingTimeInterval(-3_600)) },
                "seed \(seed)"
            )
            #expect(actual.allSatisfy { $0.interval.duration <= BackfillPlan.maximumSpan }, "seed \(seed)")
            #expect(actual.allSatisfy { request in
                request.endpoint == .forecast
                    ? request.interval.start >= firstForecastHour
                    : request.interval.end <= firstForecastHour
            }, "seed \(seed)")
        }
    }
}
