import Foundation
import MigraineLog
import RiskQuestionModule
import Testing

// 2026-12-16T14:00Z is 1_797_429_600.
@Suite
struct RiskQuestionAnswerTests {
    private static let liveStarts: [(TimeInterval, Bool)] = [
        (-60, true),
        (0, true),
        (59 * 60, true),
        (60 * 60, true),
        (60 * 60 + 1, false),
        (3 * 60 * 60, false)
    ]

    // Within the hour after it was asked, and before it as when the clock was set back, the entry
    // starts when it was asked; past the hour, when the person answered.
    @Test(arguments: liveStarts)
    func aYesAboutNowStartsWhenAskedWithinTheHourAndWhenAnsweredAfter(after: TimeInterval, startsWhenAsked: Bool) {
        let askedAt = Date(timeIntervalSince1970: 1_797_429_600)
        let answeredAt = askedAt.addingTimeInterval(after)
        let answer = RiskQuestionAnswer(
            question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)),
            answer: .yes,
            answeredAt: answeredAt
        )
        let expected = startsWhenAsked ? askedAt : answeredAt

        let actual = answer.entryStart

        #expect(actual == expected)
    }

    @Test func aYesAboutTheNightStartsAtTheHourAskedAbout() {
        let hour = Date(timeIntervalSince1970: 1_797_429_600 - 12 * 3_600)
        let answer = RiskQuestionAnswer(
            question: RiskQuestion(kind: PainKind.headache.category, moment: .overnight(hour: hour)),
            answer: .yes,
            answeredAt: Date(timeIntervalSince1970: 1_797_429_600)
        )
        let expected = hour

        let actual = answer.entryStart

        #expect(actual == expected)
    }

    // The iPhone's answer handler logs nothing for a Yes when an entry of the kind started this close
    // to it, either side.
    @Test func theDuplicateWindowIsTwoHours() {
        let expected: TimeInterval = 2 * 60 * 60

        let actual = RiskQuestionAnswer.duplicateWindow

        #expect(actual == expected)
    }

    private static let answers: [RiskQuestionAnswer.Answer] = [.yes, .no]

    // An answer given on the watch travels to the iPhone as JSON, so it must read back to the bit.
    @Test(arguments: answers)
    func anAnswerReadsBackFromItsJSON(answer: RiskQuestionAnswer.Answer) throws {
        let expected = RiskQuestionAnswer(
            question: RiskQuestion(
                kind: PainKind.other(name: try PainName("Sinus pain")).category,
                moment: .now(askedAt: Date(timeIntervalSinceReferenceDate: 819_122_400.123_456_7))
            ),
            answer: answer,
            answeredAt: Date(timeIntervalSinceReferenceDate: 819_122_461.987_654_3)
        )
        let data = try JSONEncoder().encode(expected)

        let actual = try JSONDecoder().decode(RiskQuestionAnswer.self, from: data)

        #expect(actual == expected)
    }
}
