import Foundation
import LocalNotificationsModule
import MigraineLog
import RiskQuestionModule
import Testing
@testable import MigraineRiskService

@Suite
struct LocalNotificationForecastMatchTests {
    @Test func theNotificationNamesTheKindWhoseDaysTheForecastLooksLike() {
        let expected = LocalNotification(
            identifier: "forecastMatch:highJointPainRisk",
            title: "The forecast looks like your joint pain days",
            body: "The weather around now looks like the days of your episodes of joint pain. Open Headfront to see how."
        )

        let actual = LocalNotification.forecastMatch(of: PainKind.jointPain(.knees).category)

        #expect(actual == expected)
    }

    // An identifier of its own, so it doesn't replace the warning or the question of the same kind.
    @Test func theMatchsNotificationNeverReplacesTheWarningOrTheQuestion() throws {
        let kinds = [PainKind.migraine, .headache, .jointPain(nil), .backPain].map(\.category)
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        func replaces(_ kind: PainKind.Category) throws -> Bool {
            let match = LocalNotification.forecastMatch(of: kind).identifier
            let question = try LocalNotification.riskQuestion(
                RiskQuestion(kind: kind, moment: .now(askedAt: now)),
                calendar: Calendar(identifier: .gregorian)
            )
            return match == LocalNotification.riskWarning(of: kind).identifier || match == question.identifier
        }

        let actual = try kinds.filter(replaces)

        #expect(actual.isEmpty)
    }

    @Test func noWordNamesACause() {
        let kinds = [PainKind.migraine, .headache, .jointPain(nil), .backPain].map(\.category)

        let actual = kinds.map { LocalNotification.forecastMatch(of: $0) }.filter { notification in
            (notification.title + notification.body).localizedCaseInsensitiveContains("cause")
        }

        #expect(actual.isEmpty)
    }
}
