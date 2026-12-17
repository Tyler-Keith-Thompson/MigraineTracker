import Foundation
import Testing
@testable import MigrainePrediction

@Suite
struct HighRiskAlertTests {
    @Test func theFirstHighRiskIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert()

        let actual = sut.isDue(for: .high, at: now)

        #expect(actual)
    }

    @Test func aRiskThatTurnsHighFromModerateIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .moderate, lastSent: nil)

        let actual = sut.isDue(for: .high, at: now)

        #expect(actual)
    }

    @Test func aRiskThatStaysHighIsNotDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .high, lastSent: now.addingTimeInterval(-3 * 24 * 3_600))

        let actual = sut.isDue(for: .high, at: now)

        #expect(!actual)
    }

    @Test func aRiskThatIsNotHighIsNotDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: nil)

        let actual = [RiskLevel.low, .moderate].map { sut.isDue(for: $0, at: now) }

        #expect(actual == [false, false])
    }

    @Test func aRiskThatTurnsHighASecondUnderADayAfterTheLastAlertIsNotDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: now.addingTimeInterval(-24 * 3_600 + 1))

        let actual = sut.isDue(for: .high, at: now)

        #expect(!actual)
    }

    @Test func aRiskThatTurnsHighADayAfterTheLastAlertIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: now.addingTimeInterval(-24 * 3_600))

        let actual = sut.isDue(for: .high, at: now)

        #expect(actual)
    }

    @Test func anAlertSentAfterNowCountsAsWithinTheDay() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: now.addingTimeInterval(3_600))

        let actual = sut.isDue(for: .high, at: now)

        #expect(!actual)
    }

    @Test func recordingAnAlertSentKeepsTheLevelAndTheTime() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: now.addingTimeInterval(-5 * 24 * 3_600))
        let expected = HighRiskAlert(lastLevel: .high, lastSent: now)

        let actual = sut.recording(.high, at: now, sent: true)

        #expect(actual == expected)
    }

    @Test func recordingWithNoAlertSentKeepsTheLastAlertsTime() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let lastSent = now.addingTimeInterval(-5 * 24 * 3_600)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: lastSent)
        let expected = HighRiskAlert(lastLevel: .moderate, lastSent: lastSent)

        let actual = sut.recording(.moderate, at: now, sent: false)

        #expect(actual == expected)
    }
}
