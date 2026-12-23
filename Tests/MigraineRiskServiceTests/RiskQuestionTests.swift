import Foundation
import MigraineLog
import Testing
@testable import MigraineRiskService

@Suite
struct RiskQuestionTests {
    @Test func theQuestionAboutNowAsksWhetherTheMigraineIsHere() throws {
        let askedAt = Date(timeIntervalSince1970: 1_797_379_200)
        let question = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt))
        let expected = LocalNotification(
            identifier: "riskQuestion:highMigraineRisk",
            title: "Are you having a migraine?",
            body: "Answer Yes or No. Each answer helps Headfront learn your pattern.",
            categoryIdentifier: "riskQuestion",
            userInfo: try question.userInfo()
        )

        let actual = try LocalNotification.riskQuestion(question, calendar: Calendar(identifier: .gregorian))

        #expect(actual == expected)
    }

    private static let kindsQuestions: [(PainKind, String)] = [
        (.headache, "Are you having a headache?"),
        (.jointPain(.knees), "Is your joint pain flaring?"),
        (.backPain, "Is your back pain flaring?")
    ]

    @Test(arguments: kindsQuestions)
    func eachKindsQuestionNamesIt(kind: PainKind, expected: String) throws {
        let question = RiskQuestion(kind: kind.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_379_200)))

        let actual = try LocalNotification.riskQuestion(question, calendar: Calendar(identifier: .gregorian)).title

        #expect(actual == expected)
    }

    @Test func anotherKindsQuestionNamesItAsThePersonWroteIt() throws {
        let kind = PainKind.other(name: try PainName("Sinus pain")).category
        let question = RiskQuestion(kind: kind, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_379_200)))
        let expected = "Is your Sinus pain flaring?"

        let actual = try LocalNotification.riskQuestion(question, calendar: Calendar(identifier: .gregorian)).title

        #expect(actual == expected)
    }

    @Test func theMorningQuestionNamesTheHourOnATwelveHourClock() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        let two = Date(timeIntervalSince1970: 1_797_379_200 + 2 * 3_600)
        let question = RiskQuestion(kind: PainKind.migraine.category, moment: .overnight(hour: two))
        let expected = "Did you have a migraine around 2 AM?"

        let actual = try LocalNotification.riskQuestion(question, calendar: calendar).title

        #expect(actual == expected)
    }

    @Test func theMorningQuestionNamesTheHourOnATwentyFourHourClock() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_GB")
        let two = Date(timeIntervalSince1970: 1_797_379_200 + 2 * 3_600)
        let question = RiskQuestion(kind: PainKind.jointPain(nil).category, moment: .overnight(hour: two))
        let expected = "Did your joint pain flare around 02:00?"

        let actual = try LocalNotification.riskQuestion(question, calendar: calendar).title

        #expect(actual == expected)
    }

    // Quiet hours from 22:20 name their start when the risk peaked before 23:00.
    @Test func aTimeOffTheHourIsNamedWithItsMinutesOnATwelveHourClock() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        let twentyPastTen = Date(timeIntervalSince1970: 1_797_379_200 + 22 * 3_600 + 20 * 60)
        let question = RiskQuestion(kind: PainKind.migraine.category, moment: .overnight(hour: twentyPastTen))
        let expected = "Did you have a migraine around 10:20 PM?"

        let actual = try LocalNotification.riskQuestion(question, calendar: calendar).title

        #expect(actual == expected)
    }

    private static let twentyFourHourNames: [(Int, String)] = [(7 * 60 + 5, "07:05"), (22 * 60 + 20, "22:20")]

    @Test(arguments: twentyFourHourNames)
    func aTimeOffTheHourIsNamedWithItsMinutesOnATwentyFourHourClock(minuteOfDay: Int, expected: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_GB")

        let actual = LocalNotification.timeWords(Date(timeIntervalSince1970: 1_797_379_200 + Double(minuteOfDay * 60)), calendar: calendar)

        #expect(actual == expected)
    }

    @Test func aTimeFiveMinutesPastTheHourIsNamedWithTwoDigitsOnATwelveHourClock() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        let expected = "7:05 AM"

        let actual = LocalNotification.timeWords(Date(timeIntervalSince1970: 1_797_379_200 + 7 * 3_600 + 5 * 60), calendar: calendar)

        #expect(actual == expected)
    }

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

    private static let twelveHourNames: [(Int, String)] = [(0, "12 AM"), (11, "11 AM"), (12, "12 PM"), (23, "11 PM")]

    @Test(arguments: twelveHourNames)
    func theTwelveHourClocksBoundsAreNamedAsItNamesThem(hour: Int, expected: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")

        let actual = LocalNotification.timeWords(Date(timeIntervalSince1970: 1_797_379_200 + Double(hour) * 3_600), calendar: calendar)

        #expect(actual == expected)
    }

    // The question never says risk, forecast or coming: being told one is coming can bring it on.
    @Test func noQuestionSaysRiskForecastOrComing() throws {
        let kinds = [PainKind.migraine, .headache, .jointPain(nil), .backPain].map(\.category)
        let moments = [RiskQuestion.Moment.now(askedAt: Date(timeIntervalSince1970: 0)), .overnight(hour: Date(timeIntervalSince1970: 0))]
        let words = try kinds.flatMap { kind in
            try moments.map { moment in
                let notification = try LocalNotification.riskQuestion(
                    RiskQuestion(kind: kind, moment: moment),
                    calendar: Calendar(identifier: .gregorian)
                )
                return notification.title + " " + notification.body
            }
        }

        let actual = words.filter { text in ["risk", "forecast", "coming"].contains { text.localizedCaseInsensitiveContains($0) } }

        #expect(actual.isEmpty)
    }

    @Test func theWarningSaysTheRiskIsHighForTheNextDay() {
        let expected = LocalNotification(
            identifier: "highJointPainRisk",
            title: "High joint pain risk",
            body: "Your joint pain risk is high for the next 24 hours."
        )

        let actual = LocalNotification.riskWarning(of: PainKind.jointPain(.knees).category)

        #expect(actual == expected)
    }

    private static let warningIdentifiers: [(PainKind, String)] = [
        (.migraine, "highMigraineRisk"),
        (.headache, "highHeadacheRisk"),
        (.jointPain(.knees), "highJointPainRisk"),
        (.backPain, "highBackPainRisk")
    ]

    // Each kind's warning replaces only its own, the migraine's keeping the identifier it had before.
    @Test(arguments: warningIdentifiers)
    func eachKindsWarningHasItsOwnIdentifier(kind: PainKind, expected: String) {
        let actual = LocalNotification.riskWarning(of: kind.category).identifier

        #expect(actual == expected)
    }

    // "Straße" and "STRASSE" are one kind once case-folded, though lowercasing keeps them apart, so a
    // notification of one replaces the other's.
    @Test func twoSpellingsOfOneKindShareTheirNotificationsIdentifier() throws {
        let first = PainKind.other(name: try PainName("Straße pain")).category
        let second = PainKind.other(name: try PainName("STRASSE PAIN")).category
        let expected = "highRisk:strassepain"

        let actual = [LocalNotification.riskWarning(of: first).identifier, LocalNotification.riskWarning(of: second).identifier]

        #expect(first == second)
        #expect(actual == [expected, expected])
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
