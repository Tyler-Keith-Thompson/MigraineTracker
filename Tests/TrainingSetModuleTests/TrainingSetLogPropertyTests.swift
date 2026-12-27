// Property tests: any log gives the features and weights a naive reference gives, and no example knows
// of what the log came to hold after its hour. See TrainingSetLogTests.swift for hand-worked cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
import TrainingSetModule

@Suite("TrainingSetModule: log properties", .timeLimit(.minutes(1)))
struct TrainingSetLogPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message. Up to 40 entries
    // over 20 days at quarter hours, so some fall on an hour or a span's edge exactly, of any kind and
    // trigger, a third of them logged or changed up to four days late. The reference walks every
    // entry for each hour, and works the attacks out one entry at a time from those known.
    @Test("Any log gives the features and weights a naive reference gives, in any order", .tags(.randomized))
    func anyLogMatchesTheReferenceInAnyOrder() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 60, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            func quarter(_ range: ClosedRange<Int>) -> Double { Double(generator.integer(in: range)) * 900 }
            let ownKind = PainLog.Kind.allCases[generator.integer(in: 0 ... 4)]
            let entries = (0 ..< generator.integer(in: 0 ... 40)).map { _ -> PainLog.Entry in
                let start = midnight.addingTimeInterval(quarter(0 ... 20 * 96))
                let kind = PainLog.Kind.allCases[generator.integer(in: 0 ... 4)]
                return PainLog.Entry(
                    start: start,
                    knownFrom: generator.bernoulli(0.33) ? start.addingTimeInterval(quarter(0 ... 4 * 96)) : nil,
                    kind: kind,
                    isOwnKind: kind == ownKind && (kind != .other || generator.bernoulli(0.5)),
                    triggers: Set(PainLog.Trigger.allCases.filter { _ in generator.bernoulli(0.2) })
                )
            }
            let loggingStart = midnight.addingTimeInterval(quarter(0 ... 5 * 96))
            func times() -> [Date] {
                (0 ..< generator.integer(in: 0 ... 6)).map { _ in midnight.addingTimeInterval(quarter(0 ... 20 * 96)) }
            }
            let denials = times()
            // Drawn apart from the denials, so an answer about another kind is among them.
            let answers = times()
            let weather = (0 ..< 20 * 24).map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                ))
            }
            let hours = midnight ..< midnight.addingTimeInterval(20 * 24 * 3_600)
            func examples(_ entries: [PainLog.Entry]) throws -> [TrainingExample] {
                let log = PainLog(entries: entries, ownKind: ownKind, loggingStart: loggingStart, ownKindDenials: denials, answers: answers)
                return try TrainingSet(entries: weather, migraineStarts: log.ownAttackStarts, hours: hours, log: log).examples
            }
            func age(_ start: Date, at hour: Date) -> Double { hour.timeIntervalSince(start) / 3_600 }
            func counts(_ starts: [Date], at hour: Date) -> TrainingExample.PainKindFeatures {
                var day = 0
                var week = 0
                var latest = 168.0
                for start in starts {
                    if age(start, at: hour) < 24 { day += 1 }
                    if age(start, at: hour) < 168 { week += 1 }
                    latest = min(latest, age(start, at: hour))
                }
                return .init(lastDay: day, lastWeek: week, hoursSinceLatest: latest)
            }
            func attacks(_ starts: [Date]) -> [Date] {
                var kept: [Date] = []
                for start in starts.sorted() where !kept.contains(where: { start.timeIntervalSince($0) < 86_400 }) {
                    kept.append(start)
                }
                return kept
            }
            func reference(at hour: Date) -> TrainingExample.LogFeatures {
                guard hour >= loggingStart else { return .init() }
                let known = entries.filter { $0.start <= hour && $0.knownFrom <= hour }
                var kinds: [PainLog.Kind: TrainingExample.PainKindFeatures] = [:]
                for kind in PainLog.Kind.allCases where kind != ownKind || kind == .other {
                    kinds[kind] = counts(known.filter { $0.kind == kind && !$0.isOwnKind }.map(\.start), at: hour)
                }
                var triggers: [PainLog.Trigger: Int] = [:]
                for trigger in PainLog.Trigger.allCases {
                    triggers[trigger] = known.filter { age($0.start, at: hour) < 72 && $0.triggers.contains(trigger) }.count
                }
                return .init(own: counts(attacks(known.filter(\.isOwnKind).map(\.start)), at: hour), kinds: kinds, triggers: triggers)
            }
            func weight(at hour: Date, label: Bool) -> Double {
                guard !label else { return 1 }
                var days = Double.infinity
                for sign in entries.map(\.start) + denials + answers {
                    days = min(days, abs(age(sign, at: hour)) / 24)
                }
                var said = 0.0
                for denial in denials where denial > hour && denial <= hour.addingTimeInterval(86_400) {
                    said = max(said, -age(denial, at: hour) / 24)
                }
                return (days <= 14 ? 1 : max(14 / days, 0.25)) + said
            }

            let actual = try examples(entries)

            #expect(actual.count == 20 * 24, "seed \(seed)")
            #expect(actual.allSatisfy { $0.features.log == reference(at: $0.hour) }, "seed \(seed)")
            #expect(actual.allSatisfy { abs($0.weight - weight(at: $0.hour, label: $0.label)) < 1e-9 }, "seed \(seed)")
            #expect(try examples(entries.reversed()) == actual, "seed \(seed)")
        }
    }

    // Whatever is added to a log, or changed in it, after some hour, the features of every example up
    // to that hour are the same as before.
    @Test("What the log comes to hold later changes no earlier hour's features", .tags(.randomized))
    func whatTheLogComesToHoldLaterChangesNoEarlierHoursFeatures() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 60, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let cut = generator.integer(in: 1 ... 239)
            func entry(knownFrom: ClosedRange<Int>) -> PainLog.Entry {
                let known = generator.integer(in: knownFrom)
                let kind = PainLog.Kind.allCases[generator.integer(in: 0 ... 4)]
                return PainLog.Entry(
                    start: midnight.addingTimeInterval(Double(known - generator.integer(in: 0 ... 100)) * 900),
                    knownFrom: midnight.addingTimeInterval(Double(known) * 900),
                    kind: kind,
                    isOwnKind: kind == .migraine,
                    triggers: Set(PainLog.Trigger.allCases.filter { _ in generator.bernoulli(0.3) })
                )
            }
            let before = (0 ..< generator.integer(in: 0 ... 10)).map { _ in entry(knownFrom: 0 ... cut * 4) }
            let after = (0 ..< generator.integer(in: 1 ... 10)).map { _ in entry(knownFrom: cut * 4 + 1 ... 240 * 4) }
            let weather = (0 ..< 240).map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                ))
            }
            func features(_ entries: [PainLog.Entry]) throws -> [TrainingExample.LogFeatures] {
                let log = PainLog(entries: entries, ownKind: .migraine, loggingStart: midnight)
                let hours = midnight ..< midnight.addingTimeInterval(240 * 3_600)
                return try TrainingSet(entries: weather, migraineStarts: log.ownAttackStarts, hours: hours, log: log).examples.map(\.features.log)
            }

            let expected = try features(before).prefix(cut + 1)
            let actual = try features(before + after).prefix(cut + 1)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
