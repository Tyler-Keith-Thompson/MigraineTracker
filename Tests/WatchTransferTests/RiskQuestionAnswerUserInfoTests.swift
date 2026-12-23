import Foundation
import MigraineLog
import RiskQuestionModule
import Testing
import WatchTransfer

// 2026-12-15T15:00Z is 1_797_346_800.
@Suite
struct RiskQuestionAnswerUserInfoTests {
    private static let answers: [RiskQuestionAnswer.Answer] = [.yes, .no]

    @Test(arguments: answers)
    func anAnswerReadsBackFromItsUserInfo(answer: RiskQuestionAnswer.Answer) throws {
        let expected = RiskQuestionAnswer(
            question: RiskQuestion(kind: PainKind.jointPain(.knees).category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800.25))),
            answer: answer,
            answeredAt: Date(timeIntervalSince1970: 1_797_346_861.5)
        )
        let userInfo = try expected.userInfo()

        let actual = try RiskQuestionAnswer(userInfo: userInfo)

        #expect(actual == expected)
    }

    @Test func userInfoWithoutAnAnswerIsMalformed() throws {
        let userInfo = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_346_800)).userInfo

        #expect(throws: MalformedUserInfo.self) {
            try RiskQuestionAnswer(userInfo: userInfo)
        }
    }

    @Test func anAnswerThatDoesntReadIsMalformed() {
        let userInfo: [String: Data] = ["riskQuestionAnswer": Data(#"{"answer":"maybe"}"#.utf8)]

        #expect(throws: MalformedUserInfo.self) {
            try RiskQuestionAnswer(userInfo: userInfo)
        }
    }

    // Its own key, so the iPhone's migraine receiver never reads an answer as a migraine.
    @Test func anAnswerHoldsNoMigraine() throws {
        let answer = RiskQuestionAnswer(
            question: RiskQuestion(kind: PainKind.migraine.category, moment: .overnight(hour: Date(timeIntervalSince1970: 1_797_346_800))),
            answer: .no,
            answeredAt: Date(timeIntervalSince1970: 1_797_350_400)
        )
        let userInfo = try answer.userInfo()

        #expect(throws: MalformedUserInfo.self) {
            try MigraineEntry(userInfo: userInfo)
        }
    }
}
