import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import MigraineRiskService

// Times count from 2026-12-16 00:00 UTC.
@Suite
struct KindLogTests {
    // The joint pain's log, from an entry of each kind: joint pain anywhere is its own kind, and the
    // two the person named are one kind among the features.
    @Test func eachEntryIsReadByItsKindAndTheModelsOwnKindMarked() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sinusPain = try PainName("sinus pain")
        let toothache = try PainName("toothache")
        let kinds: [PainKind] = [
            .migraine, .headache, .jointPain(.knees), .jointPain(nil), .backPain, .other(name: sinusPain), .other(name: toothache)
        ]
        let logged = kinds.enumerated().map { index, kind in
            MigraineEntry(start: midnight.addingTimeInterval(Double(index) * 3_600), kind: kind)
        }
        let expectedKinds: [PainLog.Kind] = [.migraine, .headache, .jointPain, .jointPain, .backPain, .other, .other]
        let expectedOwn = [false, false, true, true, false, false, false]

        let sut = KindLog(PainKind.jointPain(.hands).category, in: logged, loggingStart: midnight)

        #expect(sut.painLog.ownKind == .jointPain)
        #expect(sut.painLog.entries.map(\.kind) == expectedKinds)
        #expect(sut.painLog.entries.map(\.isOwnKind) == expectedOwn)
        #expect(sut.entries == [logged[2], logged[3]])
        #expect(sut.loggingStart == midnight)
    }

    // A named kind is told from another the person named, though both count as other.
    @Test func aNamedKindsOwnEntriesAreThoseOfItsNameAlone() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sinusPain = PainKind.other(name: try PainName("sinus pain"))
        let logged = [
            MigraineEntry(start: midnight, kind: sinusPain),
            MigraineEntry(start: midnight.addingTimeInterval(3_600), kind: .other(name: try PainName("toothache")))
        ]

        let sut = KindLog(sinusPain.category, in: logged, loggingStart: midnight)

        #expect(sut.painLog.ownKind == .other)
        #expect(sut.painLog.entries.map(\.kind) == [.other, .other])
        #expect(sut.painLog.entries.map(\.isOwnKind) == [true, false])
    }

    @Test func everyTriggerIsReadAsItself() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let triggers: [Triggers] = [
            Triggers([.poorSleep]), Triggers([.stress]), Triggers([.alcohol]), Triggers([.caffeine]), Triggers([.skippedMeal]),
            Triggers([.period]), Triggers([.brightLight]), Triggers([.strongSmell]), Triggers([.stress], other: try TriggerName("travel")), Triggers()
        ]
        let logged = triggers.enumerated().map { index, triggers in
            MigraineEntry(id: UUID(), start: midnight.addingTimeInterval(Double(index) * 3_600), end: nil, severity: nil, triggers: triggers)
        }
        let expected: [Set<PainLog.Trigger>] = [
            [.poorSleep], [.stress], [.alcohol], [.caffeine], [.skippedMeal], [.period], [.brightLight], [.strongSmell], [.stress, .other], []
        ]

        let sut = KindLog(PainKind.migraine.category, in: logged, loggingStart: midnight)

        #expect(sut.painLog.entries.map(\.triggers) == expected)
    }

    // Logged two hours after it started, and one from before the log kept the time of a change.
    @Test func anEntryIsKnownFromWhenItWasLastChanged() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let changed = midnight.addingTimeInterval(2 * 3_600)
        let logged = [
            MigraineEntry(id: UUID(), start: midnight, end: nil, severity: nil, changedAt: changed),
            MigraineEntry(id: UUID(), start: midnight.addingTimeInterval(3_600), end: nil, severity: nil)
        ]
        let expected = [changed, midnight.addingTimeInterval(3_600)]

        let sut = KindLog(PainKind.migraine.category, in: logged, loggingStart: midnight)

        #expect(sut.painLog.entries.map(\.knownFrom) == expected)
    }

    // A No about a headache says nothing of migraines, but does say the person was there.
    @Test func aNoToAnotherKindIsAnAnswerAndNoDenial() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let migraineNo = midnight.addingTimeInterval(3_600)
        let headacheNo = midnight.addingTimeInterval(2 * 3_600)

        let sut = KindLog(PainKind.migraine.category, in: [MigraineEntry(start: midnight)], loggingStart: midnight)
        let actual = sut.painLog(negativeAnswers: [PainKind.migraine.category: [migraineNo], PainKind.headache.category: [headacheNo]])

        #expect(actual.ownKindDenials == [migraineNo])
        #expect(actual.answers.sorted() == [migraineNo, headacheNo])
        #expect(actual.entries == sut.painLog.entries)
        #expect(actual.ownKind == .migraine)
        #expect(actual.loggingStart == midnight)
    }
}
