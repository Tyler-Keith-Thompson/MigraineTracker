import Foundation
import MigraineLog
@testable import RiskQuestionModule
import Testing

@Suite
struct RiskQuestionTests {
    @Test func oneQuestionAlwaysNamesTheSameEntry() {
        let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
        let expected = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)).entryIdentifier

        let actual = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)).entryIdentifier

        #expect(actual == expected)
    }

    @Test func anotherKindOrMomentNamesAnotherEntry() throws {
        let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
        let questions = [
            RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)),
            RiskQuestion(kind: PainKind.headache.category, moment: .now(askedAt: askedAt)),
            RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt.addingTimeInterval(1))),
            RiskQuestion(kind: PainKind.migraine.category, moment: .overnight(hour: askedAt)),
            RiskQuestion(kind: PainKind.other(name: try PainName("Sinus pain")).category, moment: .now(askedAt: askedAt))
        ]
        let expected = questions.count

        let actual = Set(questions.map(\.entryIdentifier)).count

        #expect(actual == expected)
    }

    // RFC 9562: version 5 in the high nibble of byte 6, the variant 0b10 in the top bits of byte 8.
    // Sixteen questions, so a digest whose bytes hold those bits by chance can't pass for all of them.
    @Test func theEntrysIdentifierIsANameBasedVersionFiveUUID() {
        let questions = (0 ..< 16).map { hour in
            let time = Date(timeIntervalSince1970: 1_797_379_200 + Double(hour) * 3_600)
            return RiskQuestion(kind: PainKind.backPain.category, moment: .overnight(hour: time))
        }
        let expected = [[UInt8]](repeating: [0x50, 0x80], count: 16)

        let actual = questions.map { question in
            let bytes = question.entryIdentifier.uuid
            return [bytes.6 & 0xF0, bytes.8 & 0xC0]
        }

        #expect(actual == expected)
    }

    @Test func aQuestionReadsBackFromItsUserInfo() throws {
        let expected = RiskQuestion(kind: PainKind.headache.category, moment: .overnight(hour: Date(timeIntervalSince1970: 1_797_379_200)))
        let userInfo: [AnyHashable: Any] = try expected.userInfo()

        let actual = try RiskQuestion(userInfo: userInfo)

        #expect(actual == expected)
    }

    @Test func aNotificationWithoutAQuestionIsNotAnAnswer() {
        let userInfo: [AnyHashable: Any] = ["riskQuestion": "not json"]

        #expect(throws: NotAnAnswer()) {
            try RiskQuestion(userInfo: userInfo)
        }
    }

    private static let actions: [(String, RiskQuestionAnswer.Answer)] = [("riskQuestion.yes", .yes), ("riskQuestion.no", .no)]

    @Test(arguments: actions)
    func eachActionIsItsAnswer(action: String, expected: RiskQuestionAnswer.Answer) throws {
        let question = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_379_200)))
        let userInfo: [AnyHashable: Any] = try question.userInfo()

        let actual = try RiskQuestionAnswer(actionIdentifier: action, userInfo: userInfo, answeredAt: Date(timeIntervalSince1970: 1_797_379_260))

        #expect(actual.answer == expected)
        #expect(actual.question == question)
    }

    // Tapping the notification itself, or dismissing it, answers neither.
    @Test(arguments: ["com.apple.UNNotificationDefaultActionIdentifier", "com.apple.UNNotificationDismissActionIdentifier"])
    func anyOtherActionIsNotAnAnswer(action: String) throws {
        let question = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_379_200)))
        let userInfo: [AnyHashable: Any] = try question.userInfo()

        #expect(throws: NotAnAnswer()) {
            try RiskQuestionAnswer(actionIdentifier: action, userInfo: userInfo, answeredAt: Date(timeIntervalSince1970: 1_797_379_260))
        }
    }

    #if canImport(UserNotifications)
        // Neither action opens the app or asks to unlock, so both answer from the lock screen.
        @Test func theCategoryHasYesAndNoThatAnswerFromTheLockScreen() {
            let category = RiskQuestionCategory.notificationCategory
            let expected = ["riskQuestion.yes:Yes:0", "riskQuestion.no:No:0"]

            let actual = category.actions.map { "\($0.identifier):\($0.title):\($0.options.rawValue)" }

            #expect(category.identifier == "riskQuestion")
            #expect(actual == expected)
        }
    #endif
}
