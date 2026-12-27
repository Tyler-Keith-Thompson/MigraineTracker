import BarometerService
import Foundation
import PressureHistory
import Testing
@testable import TrainingSetModule

// The log's part in the examples. Times count from 2026-12-16 00:00 UTC, with a weather reading each
// hour unless a test says otherwise.
@Suite
struct TrainingSetLogTests {
    // A migraine's model at 200:00. Of the migraines, the entries at 100, 110 and 190 are attacks from
    // 100 and 190: one in the day, two in the week, the latest 10 hours ago. Of the headaches, 176.5 is
    // in the day, 176 a day ago exactly and 32 a week ago exactly, so neither span holds it. The knees
    // and the back 100 and 400 hours ago count for the week and for nothing. The triggers of the last
    // three days: stress twice, poor sleep once, and none of 128's, three days ago exactly.
    @Test func aHandWorkedHourCountsEachKindAndTriggerLoggedBeforeIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func hour(_ hour: Double) -> Date { midnight.addingTimeInterval(hour * 3_600) }
        let log = PainLog(
            entries: [
                .init(start: hour(100), kind: .migraine, isOwnKind: true, triggers: [.alcohol]),
                .init(start: hour(110), kind: .migraine, isOwnKind: true),
                .init(start: hour(190), kind: .migraine, isOwnKind: true, triggers: [.stress]),
                .init(start: hour(32), kind: .headache, isOwnKind: false),
                .init(start: hour(128), kind: .headache, isOwnKind: false, triggers: [.caffeine]),
                .init(start: hour(176), kind: .headache, isOwnKind: false, triggers: [.stress, .poorSleep]),
                .init(start: hour(176.5), kind: .headache, isOwnKind: false),
                .init(start: hour(100), kind: .jointPain, isOwnKind: false),
                .init(start: hour(-200), kind: .backPain, isOwnKind: false),
                // Not started yet.
                .init(start: hour(200.5), kind: .headache, isOwnKind: false, triggers: [.period])
            ],
            ownKind: .migraine,
            loggingStart: hour(-200)
        )
        let expected = TrainingExample.LogFeatures(
            own: .init(lastDay: 1, lastWeek: 2, hoursSinceLatest: 10),
            kinds: [
                .headache: .init(lastDay: 1, lastWeek: 3, hoursSinceLatest: 23.5),
                .jointPain: .init(lastDay: 0, lastWeek: 1, hoursSinceLatest: 100),
                .backPain: .init(lastDay: 0, lastWeek: 0, hoursSinceLatest: 168),
                .other: .init(lastDay: 0, lastWeek: 0, hoursSinceLatest: 168)
            ],
            triggers: [
                .poorSleep: 1, .stress: 2, .alcohol: 0, .caffeine: 0, .skippedMeal: 0, .period: 0, .brightLight: 0, .strongSmell: 0, .other: 0
            ]
        )
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: hour(200),
            source: .weather
        ))

        let example = try #require(try TrainingSet(
            entries: [weather],
            migraineStarts: log.ownAttackStarts,
            hours: hour(200) ..< hour(201),
            log: log
        ).examples.first)

        #expect(example.features.log == expected)
    }

    // An own kind the person named keeps its place, and the others they named the shared one.
    @Test func aNamedKindsModelReadsTheOtherNamedKindsApart() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let log = PainLog(
            entries: [
                .init(start: midnight, kind: .other, isOwnKind: true),
                .init(start: midnight.addingTimeInterval(2 * 3_600), kind: .other, isOwnKind: false)
            ],
            ownKind: .other,
            loggingStart: midnight
        )

        let sut = TrainingExample.LogFeatures(log, at: midnight.addingTimeInterval(5 * 3_600))

        #expect(sut.own == .init(lastDay: 1, lastWeek: 1, hoursSinceLatest: 5))
        #expect(sut.kinds[.other] == .init(lastDay: 1, lastWeek: 1, hoursSinceLatest: 3))
        #expect(Set(sut.kinds.keys) == Set(PainLog.Kind.allCases))
    }

    // A headache at 10:00 the person added at 30:00, and one at 12:00 whose trigger they set, or whose
    // start they moved, at 40:00: neither says anything at an hour before the log held it so. From
    // then on the first counts by its start, 20 hours before 30:00.
    @Test func anEntryAddedOrChangedLaterSaysNothingOfTheHoursBefore() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func hour(_ hour: Double) -> Date { midnight.addingTimeInterval(hour * 3_600) }
        let log = PainLog(
            entries: [
                .init(start: hour(10), knownFrom: hour(30), kind: .headache, isOwnKind: false),
                .init(start: hour(12), knownFrom: hour(40), kind: .headache, isOwnKind: false, triggers: [.stress])
            ],
            ownKind: .migraine,
            loggingStart: midnight
        )
        let weather = (0 ..< 48).map { index in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: hour(Double(index)),
                source: .weather
            ))
        }
        let expectedWeek = (0 ..< 48).map { $0 < 30 ? 0 : $0 < 40 ? 1 : 2 }
        let expectedStress = (0 ..< 48).map { $0 < 40 ? 0 : 1 }

        let examples = try TrainingSet(entries: weather, migraineStarts: [], hours: midnight ..< hour(48), log: log).examples

        #expect(examples.map { $0.features.log.kinds[.headache]?.lastWeek } == expectedWeek)
        #expect(examples.map { $0.features.log.triggers?[.stress] } == expectedStress)
        #expect(examples[30].features.log.kinds[.headache]?.hoursSinceLatest == 20)
        #expect(examples[29].features.log.kinds[.headache]?.hoursSinceLatest == 168)
    }

    // The log says nothing before the person began it, rather than that nothing hurt; with none given,
    // nothing at all, and each hour counts 1.
    @Test func beforeTheLoggingAndWithoutALogEveryFeatureIsMissing() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let log = PainLog(
            entries: [.init(start: midnight.addingTimeInterval(3_600), kind: .migraine, isOwnKind: true)],
            ownKind: .migraine,
            loggingStart: midnight.addingTimeInterval(3_600)
        )
        let weather = (0 ..< 3).map { index in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(index) * 3_600),
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3 * 3_600)

        let logged = try TrainingSet(entries: weather, migraineStarts: log.ownAttackStarts, hours: hours, log: log).examples
        let without = try TrainingSet(entries: weather, migraineStarts: log.ownAttackStarts, hours: hours).examples

        #expect(logged[0].features.log == .init())
        #expect(logged[1].features.log.own == .init(lastDay: 1, lastWeek: 1, hoursSinceLatest: 0))
        #expect(without.allSatisfy { $0.features.log == .init() && $0.weight == 1 })
        #expect(logged.map(\.label) == without.map(\.label))
    }

    // Hours 0 and 10 without an attack after them, a No at 12: each takes the log's weight, 12 and 2
    // hours of 24 over 1. At 20 a migraine follows, so the hour counts 1.
    @Test func eachExampleTakesItsWeightFromTheLog() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func hour(_ hour: Double) -> Date { midnight.addingTimeInterval(hour * 3_600) }
        let log = PainLog(
            entries: [.init(start: hour(40), kind: .migraine, isOwnKind: true)],
            ownKind: .migraine,
            loggingStart: midnight,
            ownKindDenials: [hour(12), hour(30)]
        )
        let weather = [0, 10, 20].map { index in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: hour(index),
                source: .weather
            ))
        }
        let expected = [1.5, 1 + 20.0 / 24, 1]

        let actual = try TrainingSet(entries: weather, migraineStarts: log.ownAttackStarts, hours: midnight ..< hour(24), log: log).examples

        #expect(actual.map(\.label) == [false, false, true])
        #expect(zip(actual.map(\.weight), expected).allSatisfy { abs($0 - $1) < 1e-12 }, "\(actual.map(\.weight))")
    }

    // The features of 10:00, read at 10:40: a headache logged at 10:20 counts, 20 minutes ago, one
    // whose start is still to come doesn't, and one another device says it changed an hour from now
    // does, as the log holds it. Nothing else changes.
    @Test func readNowAnEntryLoggedSinceTheHourCountsAtOnce() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func hour(_ hour: Double) -> Date { midnight.addingTimeInterval(hour * 3_600) }
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_013,
                rateOfChange: nil,
                threeHourChange: -2,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil
        )
        let now = hour(10 + 2.0 / 3)
        let log = PainLog(
            entries: [
                .init(start: hour(10 + 1.0 / 3), kind: .headache, isOwnKind: false, triggers: [.stress]),
                .init(start: hour(11), kind: .headache, isOwnKind: false),
                .init(start: hour(8), knownFrom: hour(12), kind: .backPain, isOwnKind: false)
            ],
            ownKind: .migraine,
            loggingStart: midnight
        )

        let actual = features.reading(log, now: now)

        #expect(actual.log.kinds[.headache]?.lastDay == 1)
        #expect(abs((actual.log.kinds[.headache]?.hoursSinceLatest ?? 0) - 1.0 / 3) < 1e-9)
        #expect(actual.log.kinds[.backPain]?.lastDay == 1)
        #expect(actual.log.triggers?[.stress] == 1)
        #expect(actual.log.own == .init(lastDay: 0, lastWeek: 0, hoursSinceLatest: 168))
        #expect(actual.weather == features.weather)
        #expect(features.log == .init())
    }
}
