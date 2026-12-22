// Property tests: any history, episodes and hunch give the counts a naive reference does. Each test is
// self-contained; see HunchCheckTests.swift for hand-worked cases.

import Foundation
import Generators
import Hunches
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: hunch check properties", .timeLimit(.minutes(1)))
struct HunchCheckPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Up to 40 days of hours, each with the weather or not, its level
    // now and then under the threshold and the temperature's fall over a day now and then present;
    // up to four entries of two kinds at any minute, some close together; a hunch on the pressure,
    // and on the temperature or not, about every kind or migraines alone. In GMT, so a day back is 24
    // hours back. The reference reads the hours one by one: an hour holds when each condition has a
    // value there that holds; a window, 24 hours before an hour to 8 after, answers when its hour has
    // weather and each condition a value at 17 of its 33 hours or more; an episode of the hunch's
    // kinds counts when its window answers, held when an hour of the window holds. Its ordinary days
    // are the same hour each of the 90 days before each one counted, whose window starts at or after
    // the first whole hour of logging and has no hour within a day of an episode's start, each
    // counted when its window answers, held when an hour of it holds.
    @Test("Any history gives the counts the naive reference does", .tags(.randomized))
    func anyHistoryMatchesTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let origin = 1_767_607_200.0
            let hours = generator.integer(in: 0 ... 40 * 24)
            let density = generator.uniform(in: 0.3 ..< 1)
            var features: [Int: TrainingExample.Features] = [:]
            for index in 0 ..< hours where generator.bernoulli(density) {
                let level = generator.bernoulli(0.05) ? 995.0 : 1_013
                let fall: Double? = generator.bernoulli(0.7) ? generator.uniform(in: -15 ..< 5) : nil
                features[Int(origin / 3_600) + index] = TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: level, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: fall.map {
                            TrainingExample.ConditionFeatures(
                                level: 5, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: $0
                            )
                        }
                    )
                )
            }
            let span = Double(max(hours, 1)) * 3_600
            let entries = (0 ..< generator.integer(in: 0 ... 4)).map { _ in
                MigraineEntry(
                    start: Date(timeIntervalSince1970: origin + generator.uniform(in: 0 ..< span)),
                    kind: generator.bernoulli(0.75) ? .migraine : .headache
                )
            }
            let onlyMigraines = generator.bernoulli(0.5)
            let withTemperature = generator.bernoulli(0.5)
            let pressure = try? HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
            let temperature = try? HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 5)
            let conditions = [pressure] + (withTemperature ? [temperature] : [])
            guard let hunch = try? Hunch(
                kinds: onlyMigraines ? .only(PainKind.migraine.category) : .all,
                conditions: conditions.compactMap(\.self)
            ) else {
                Issue.record("seed \(seed): no hunch")
                return
            }
            let examples = features.sorted { $0.key < $1.key }.map { hour, hourFeatures in
                TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: hourFeatures, label: false)
            }

            func value(_ condition: HunchCondition, _ hour: Int) -> Double? {
                condition.series == .weatherPressure
                    ? features[hour]?.weather.level
                    : features[hour]?.conditions.temperature?.twentyFourHourChange
            }
            func holds(_ hour: Int) -> Bool {
                hunch.conditions.allSatisfy { condition in value(condition, hour).map(condition.holds(at:)) ?? false }
            }
            func answers(around hour: Int) -> Bool {
                features[hour] != nil && hunch.conditions.allSatisfy { condition in
                    (hour - 24 ... hour + 8).filter { value(condition, $0) != nil }.count >= 17
                }
            }
            func held(around hour: Int) -> Bool {
                (hour - 24 ... hour + 8).contains(where: holds)
            }
            let starts = entries.filter { !onlyMigraines || $0.kind == .migraine }.map(\.start)
            let firstLoggedHour = entries.map { Int(($0.start.timeIntervalSince1970 / 3_600).rounded(.up)) }.min() ?? .min
            let counted = starts.filter { start in
                let hour = Int((start.timeIntervalSince1970 / 3_600).rounded(.down))
                return answers(around: hour)
            }
            let heldBefore = counted.filter { held(around: Int(($0.timeIntervalSince1970 / 3_600).rounded(.down))) }.count
            func isNearAnEpisode(_ hour: Int) -> Bool {
                let time = Double(hour) * 3_600
                return starts.contains { abs(time - $0.timeIntervalSince1970) < 86_400 }
            }
            func isOrdinary(_ day: Int) -> Bool {
                day - 24 >= firstLoggedHour && !(day - 24 ... day + 8).contains(where: isNearAnEpisode)
            }
            var days = Set<Int>()
            for start in counted {
                let hour = Int((start.timeIntervalSince1970 / 3_600).rounded(.down))
                days.formUnion((1 ... 90).map { hour - 24 * $0 }.filter(isOrdinary))
            }
            let answered = days.filter(answers(around:))
            let expectedRate = answered.count < 7
                ? nil
                : BaseRate(ordinaryDays: answered.count, exposedOrdinaryDays: answered.filter(held(around:)).count)
            let expectedLastHeld = features.keys.filter(holds).max().map { Date(timeIntervalSince1970: Double($0) * 3_600) }

            let actual = try? HunchCheck(
                hunch: hunch,
                examples: examples,
                entries: entries,
                calendar: TrainingSet.gregorianInGMT,
                now: Date(timeIntervalSince1970: origin + span)
            )

            #expect(actual?.episodes == counted.count, "seed \(seed)")
            #expect(actual?.heldBeforeEpisodes == heldBefore, "seed \(seed)")
            #expect(actual?.ordinaryDays == expectedRate, "seed \(seed)")
            #expect(actual?.lastHeld == expectedLastHeld, "seed \(seed)")
        }
    }
}
