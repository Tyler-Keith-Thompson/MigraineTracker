import Foundation
import LocalNotificationsModule
import MigraineLog
import RiskQuestionModule
import Testing

// 2026-12-15T15:00Z is 1_797_346_800.
@Suite
struct UnsavedYesTests {
    private static let titles: [(PainKind, String)] = [
        (.migraine, "Your migraine wasn't saved"),
        (.headache, "Your headache wasn't saved"),
        (.jointPain(.knees), "Your joint pain wasn't saved"),
        (.backPain, "Your back pain wasn't saved")
    ]

    @Test(arguments: titles)
    func theTitleNamesTheKindAskedAbout(kind: PainKind, expected: String) {
        let question = RiskQuestion(kind: kind.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800)))

        let actual = LocalNotification.unsavedYes(to: question, answeredOn: .iPhone).title

        #expect(actual == expected)
    }

    private static let identifiers: [(PainKind, String)] = [
        (.migraine, "unsavedYes:highMigraineRisk"),
        (.headache, "unsavedYes:highHeadacheRisk"),
        (.jointPain(.knees), "unsavedYes:highJointPainRisk"),
        (.backPain, "unsavedYes:highBackPainRisk")
    ]

    @Test(arguments: identifiers)
    func eachKindHasAnIdentifierOfItsOwn(kind: PainKind, expected: String) {
        let question = RiskQuestion(kind: kind.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800)))

        let actual = LocalNotification.unsavedYes(to: question, answeredOn: .iPhone).identifier

        #expect(actual == expected)
    }

    @Test func anotherKindIsNamedAsThePersonWroteIt() throws {
        let kind = PainKind.other(name: try PainName("Sinus pain"))
        let question = RiskQuestion(kind: kind.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800)))
        let expected = LocalNotification(
            identifier: "unsavedYes:highRisk:sinuspain",
            title: "Your Sinus pain wasn't saved",
            body: "Open Headfront to log it."
        )

        let actual = LocalNotification.unsavedYes(to: question, answeredOn: .iPhone)

        #expect(actual == expected)
    }

    private static let bodiesOnIPhone: [(RiskQuestion.Moment, String)] = [
        (.now(askedAt: Date(timeIntervalSince1970: 1_797_346_800)), "Open Headfront to log it."),
        (.overnight(hour: Date(timeIntervalSince1970: 1_797_346_800)), "Open Headfront and add it in History.")
    ]

    // Whole, so it offers no actions and carries no question to answer.
    @Test(arguments: bodiesOnIPhone)
    func onTheIPhoneTheBodySaysWhereToLogIt(moment: RiskQuestion.Moment, body: String) {
        let question = RiskQuestion(kind: PainKind.migraine.category, moment: moment)
        let expected = LocalNotification(
            identifier: "unsavedYes:highMigraineRisk",
            title: "Your migraine wasn't saved",
            body: body,
            categoryIdentifier: nil,
            userInfo: [:]
        )

        let actual = LocalNotification.unsavedYes(to: question, answeredOn: .iPhone)

        #expect(actual == expected)
    }

    private static let bodiesOnWatch: [(RiskQuestion.Moment, String)] = [
        (.now(askedAt: Date(timeIntervalSince1970: 1_797_346_800)), "Open Headfront on your iPhone to log it."),
        (.overnight(hour: Date(timeIntervalSince1970: 1_797_346_800)), "Open Headfront on your iPhone and add it in History.")
    ]

    // Whole, so it offers no actions and carries no question to answer.
    @Test(arguments: bodiesOnWatch)
    func onTheWatchTheBodySendsThePersonToTheIPhone(moment: RiskQuestion.Moment, body: String) {
        let question = RiskQuestion(kind: PainKind.migraine.category, moment: moment)
        let expected = LocalNotification(
            identifier: "unsavedYes:highMigraineRisk",
            title: "Your migraine wasn't saved",
            body: body,
            categoryIdentifier: nil,
            userInfo: [:]
        )

        let actual = LocalNotification.unsavedYes(to: question, answeredOn: .watch)

        #expect(actual == expected)
    }
}
