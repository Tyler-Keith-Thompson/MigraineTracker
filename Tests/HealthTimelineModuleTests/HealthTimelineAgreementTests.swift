import BarometerService
import Foundation
import Generators
import HealthService
import InsightsModule
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import HealthTimelineModule

// A session of sleep is written twice, here for the chart and in TrainingSetModule for the predictions
// (SleepSession says why). These hold the two to one answer: at any hour, the hours asleep an example
// carries are those of the longest of this module's sessions that was over in the 18 hours before it.
// So is what is usual (UsualValue.swift says why), and what counts as well below it.
@Suite("HealthTimelineModule: agreement with the predictions", .timeLimit(.minutes(1)))
struct HealthTimelineAgreementTests {
    // propertyCheck supplies only the seed; a failure replays from the seed in its message.
    @Test("The predictions' main sleep is the longest of these sessions", .tags(.randomized))
    func theMainSleepIsTheLongestOfTheseSessions() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 60, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let samples = (0 ..< generator.integer(in: 0 ... 25)).map { _ in
                // On twentieths of an hour, so breaks of exactly two hours come up.
                let start = midnight.addingTimeInterval(Double(generator.integer(in: -40 * 20 ... 46 * 20)) * 180)
                let length = Double(generator.integer(in: 0 ... 5 * 20)) * 180
                return HealthSample(start: start, end: start.addingTimeInterval(generator.bernoulli(0.05) ? -180 : length), value: 1)
            }
            let entries = (0 ..< 48).map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                ))
            }

            let examples = try TrainingSet(
                entries: entries,
                migraineStarts: [],
                hours: midnight ..< midnight.addingTimeInterval(48 * 3_600),
                health: HealthSamples([.sleep: samples])
            ).examples

            #expect(examples.count == 48)
            for example in examples {
                // What had begun by the hour; a session with a record still running isn't over.
                let begun = samples.compactMap(\.validInterval).filter { $0.start <= example.hour }
                let expected = SleepSession.sessions(of: begun)
                    .filter { $0.interval.end <= example.hour && $0.interval.end > example.hour.addingTimeInterval(-18 * 3_600) }
                    .max { ($0.asleep, $0.interval.end) < ($1.asleep, $1.interval.end) }
                    .map { $0.asleep / 3_600 }
                #expect(example.features.health.sleepHours == expected, "seed \(seed), hour \(example.hour)")
            }
        }
    }

    @Test func theUsualValueReadsAsManyDaysAndIsLeftOutBelowAsFew() {
        #expect(HealthTimeline.usualDays == TrainingExample.HealthBaselines.days)
        #expect(HealthTimeline.fewestUsualDays == TrainingExample.HealthBaselines.fewestDays)
    }

    // The insights' limit is in percent under the usual.
    @Test func aHeartRateVariabilityIsWellBelowTheUsualWhereTheInsightsSayItIs() throws {
        let percent = try #require(Exposure.lowHeartRateVariability.threshold)

        #expect(HealthTimeline.wellBelowUsualShare == 1 - percent / 100)
    }

    // One sample at most a day, at 8:00 AM, as with several the predictions read the latest and the chart the mean.
    // At midnight, the 30 spans of 24 hours that end a day or more before are the 30 days before the last.
    @Test("With a sample a day, a day's usual is the predictions' at the end of it", .tags(.randomized))
    func aDaysUsualIsThePredictionsBaseline() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        await propertyCheck(count: 60, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            // The day that ends at midnight, always, and those before it by chance, about 7 of the 30 or more.
            let chance = generator.uniform(in: 0.1 ..< 1)
            let samples = (1 ... 40).compactMap { day -> HealthSample? in
                let isRecorded = generator.bernoulli(chance)
                let value = Double(generator.integer(in: 20 ... 90))
                let start = midnight.addingTimeInterval(Double(-day) * 86_400 + 8 * 3_600)
                return isRecorded || day == 1 ? HealthSample(start: start, end: start, value: value) : nil
            }
            let health = HealthSamples([.heartRateVariability: samples])
            let reading = PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: midnight, source: .weather)

            let examples = try TrainingSet(
                entries: [.reading(reading)], migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(3_600), health: health
            ).examples
            let sut = HealthTimeline(health, over: DateInterval(start: midnight.addingTimeInterval(-86_400), end: midnight), calendar: calendar)

            #expect(examples.count == 1, "seed \(seed)")
            #expect(sut.heartRateVariability.last?.usual == examples.first?.features.health.baselines.heartRateVariability, "seed \(seed)")
        }
    }
}
