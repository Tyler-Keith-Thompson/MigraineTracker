import Foundation
import Testing
@testable import TrainingSetModule

// Times count from 2026-12-16 00:00 UTC, the logging's start.
@Suite
struct PainLogTests {
    // Entries at 0, 5, 23.5, 24, 30, 47.5 and 72 hours. The attack from 0 takes in those before 24,
    // the entry at 24 begins the next, which takes in 30 and 47.5, and 72 is one of its own.
    @Test func entriesWithinADayOfAnAttacksFirstAreThatAttack() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func hour(_ hour: Double) -> Date { midnight.addingTimeInterval(hour * 3_600) }
        let starts = [30, 0, 72, 23.5, 24, 5, 47.5].map(hour)
        let expected = [0, 24, 72].map(hour)

        let actual = PainLog.attackStarts(of: starts)

        #expect(actual == expected)
        #expect(PainLog.attackStarts(of: [Date]()).isEmpty)
        #expect(PainLog.attackStarts(of: [midnight, midnight]) == [midnight])
    }

    // The headache between the migraines is another kind, so it neither joins an attack nor begins one.
    @Test func theOwnAttacksAreOfTheModelsKindAlone() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func hour(_ hour: Double) -> Date { midnight.addingTimeInterval(hour * 3_600) }
        let sut = PainLog(
            entries: [
                PainLog.Entry(start: hour(40), kind: .migraine, isOwnKind: true),
                PainLog.Entry(start: hour(12), kind: .headache, isOwnKind: false),
                PainLog.Entry(start: hour(20), kind: .migraine, isOwnKind: true),
                PainLog.Entry(start: hour(50), kind: .migraine, isOwnKind: true)
            ],
            ownKind: .migraine,
            loggingStart: midnight
        )
        let expected = [hour(20), hour(50)]

        #expect(sut.ownAttackStarts == expected)
        #expect(sut.entries.map(\.start) == [hour(12), hour(20), hour(40), hour(50)])
    }

    // The log can't have held an entry before it started, so an earlier time counts as its start.
    @Test func anEntryIsKnownFromItsStartAtTheEarliest() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)

        let unsaid = PainLog.Entry(start: midnight, kind: .migraine, isOwnKind: true)
        let before = PainLog.Entry(start: midnight, knownFrom: midnight.addingTimeInterval(-60), kind: .migraine, isOwnKind: true)
        let after = PainLog.Entry(start: midnight, knownFrom: midnight.addingTimeInterval(60), kind: .migraine, isOwnKind: true)

        #expect(unsaid.knownFrom == midnight)
        #expect(before.knownFrom == midnight)
        #expect(after.knownFrom == midnight.addingTimeInterval(60))
    }

    @Test func anEntryWhoseDateIsDamagedIsLeftOut() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = PainLog(
            entries: [.nan, .infinity, -.infinity, 1_797_379_200].map {
                PainLog.Entry(start: Date(timeIntervalSince1970: $0), kind: .migraine, isOwnKind: true)
            },
            ownKind: .migraine,
            loggingStart: midnight
        )

        #expect(sut.entries.map(\.start) == [midnight])
    }

    // One entry, at 0. An hour within 14 days of it counts in full, one 28 days off half, one 56 off a
    // quarter, and no hour less; before the entry as after it.
    @Test(arguments: [(0.0, 1.0), (1, 1), (14, 1), (28, 0.5), (56, 0.25), (57, 0.25), (1_000, 0.25), (-14, 1), (-28, 0.5)])
    func anHourFarFromAnySignOfUseCountsLess(days: Double, expected: Double) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = PainLog(
            entries: [PainLog.Entry(start: midnight, kind: .headache, isOwnKind: false)],
            ownKind: .migraine,
            loggingStart: midnight
        )

        let actual = sut.weight(at: midnight.addingTimeInterval(days * 24 * 3_600), label: false)

        #expect(abs(actual - expected) < 1e-12)
    }

    // An hour an attack followed is what the person logged: it counts 1 however long the silence and
    // whatever they answered.
    @Test func anHourBeforeAnAttackCountsOne() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hour = midnight.addingTimeInterval(100 * 24 * 3_600)
        let sut = PainLog(
            entries: [PainLog.Entry(start: midnight, kind: .migraine, isOwnKind: true)],
            ownKind: .migraine,
            loggingStart: midnight,
            ownKindDenials: [hour.addingTimeInterval(12 * 3_600)]
        )

        #expect(sut.weight(at: hour, label: true) == 1)
        #expect(sut.weight(at: hour, label: false) == 1.5)
    }

    // A No to a migraine at 0: an hour before it, its day had an hour behind it when the person
    // answered, a day before it all 24. From the No on, and more than a day before it, it says nothing.
    @Test(arguments: [(-1.0, 1 + 1.0 / 24), (-6, 1.25), (-24, 2), (-24.5, 1), (0, 1), (1, 1)])
    func aNoAddsTheShareOfTheHoursDayThatHadPassed(hours: Double, expected: Double) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = PainLog(entries: [], ownKind: .migraine, loggingStart: midnight, ownKindDenials: [midnight], answers: [midnight])

        let actual = sut.weight(at: midnight.addingTimeInterval(hours * 3_600), label: false)

        #expect(abs(actual - expected) < 1e-12)
    }

    // Noes 6 and 18 hours after the hour: the later one's 18 of 24, not the sum. Over a horizon of 12
    // hours only the first speaks for it, half of the hours.
    @Test func theNoThatSaysMostCountsAlone() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = PainLog(
            entries: [],
            ownKind: .migraine,
            loggingStart: midnight,
            ownKindDenials: [6, 18].map { midnight.addingTimeInterval($0 * 3_600) }
        )

        #expect(sut.weight(at: midnight, label: false) == 1.75)
        #expect(sut.weight(at: midnight, label: false, horizonInHours: 12) == 1.5)
    }

    // An answer about another kind shows the person was there, and says nothing of the model's kind.
    @Test func anAnswerAboutAnotherKindEndsTheSilenceAndAddsNothing() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hour = midnight.addingTimeInterval(56 * 24 * 3_600)
        let entries = [PainLog.Entry(start: midnight, kind: .migraine, isOwnKind: true)]
        let silent = PainLog(entries: entries, ownKind: .migraine, loggingStart: midnight)
        let answered = PainLog(entries: entries, ownKind: .migraine, loggingStart: midnight, answers: [hour.addingTimeInterval(12 * 3_600)])

        #expect(silent.weight(at: hour, label: false) == 0.25)
        #expect(answered.weight(at: hour, label: false) == 1)
    }

    @Test func withNothingLoggedOrAnsweredAnHourCountsAQuarter() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = PainLog(entries: [], ownKind: .migraine, loggingStart: midnight)

        #expect(sut.weight(at: midnight, label: false) == 0.25)
    }
}
