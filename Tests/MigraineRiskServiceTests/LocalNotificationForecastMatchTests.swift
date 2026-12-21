import MigraineLog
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

    // An identifier of its own, so it doesn't replace the high risk's notification of the same kind.
    @Test func theMatchsNotificationNeverReplacesTheHighRisks() {
        let kinds = [PainKind.migraine, .headache, .jointPain(nil), .backPain].map(\.category)

        let actual = kinds.filter { LocalNotification.forecastMatch(of: $0).identifier == LocalNotification.highRisk(of: $0).identifier }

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
