import Foundation
import Testing
@testable import MigrainePrediction

@Suite
struct HighRiskAlertTests {
    @Test func theFirstHighRiskIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert()

        let actual = sut.isDue(for: .high, certainty: .strongPattern, at: now, lastEntryStart: nil)

        #expect(actual)
    }

    @Test func aRiskThatTurnsHighFromModerateIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .moderate, lastSent: nil)

        let actual = sut.isDue(for: .high, certainty: .strongPattern, at: now, lastEntryStart: nil)

        #expect(actual)
    }

    @Test func aRiskThatStaysHighIsNotDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .high, lastSent: now.addingTimeInterval(-3 * 24 * 3_600))

        let actual = sut.isDue(for: .high, certainty: .strongPattern, at: now, lastEntryStart: nil)

        #expect(!actual)
    }

    @Test func aRiskThatIsNotHighIsNotDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: nil)

        let actual = [RiskLevel.low, .moderate].map { sut.isDue(for: $0, certainty: .strongPattern, at: now, lastEntryStart: nil) }

        #expect(actual == [false, false])
    }

    @Test func aRiskThatTurnsHighASecondUnderADayAfterTheLastAlertIsNotDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: now.addingTimeInterval(-24 * 3_600 + 1))

        let actual = sut.isDue(for: .high, certainty: .strongPattern, at: now, lastEntryStart: nil)

        #expect(!actual)
    }

    @Test func aRiskThatTurnsHighADayAfterTheLastAlertIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: now.addingTimeInterval(-24 * 3_600))

        let actual = sut.isDue(for: .high, certainty: .strongPattern, at: now, lastEntryStart: nil)

        #expect(actual)
    }

    @Test func anAlertSentAfterNowCountsAsWithinTheDay() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: now.addingTimeInterval(3_600))

        let actual = sut.isDue(for: .high, certainty: .strongPattern, at: now, lastEntryStart: nil)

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

    @Test func recordingALevelKeepsTheMatchRecord() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let matchSent = now.addingTimeInterval(-3_600)
        let sut = HighRiskAlert(lastLevel: .low, lastSent: nil, lastMatched: true, lastMatchSent: matchSent)
        let expected = HighRiskAlert(lastLevel: .high, lastSent: now, lastMatched: true, lastMatchSent: matchSent)

        let actual = sut.recording(.high, at: now, sent: true)

        #expect(actual == expected)
    }

    @Test func theFirstMatchIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert()

        let actual = sut.isMatchDue(true, at: now)

        #expect(actual)
    }

    @Test func noMatchIsNeverDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let records = [HighRiskAlert(), HighRiskAlert(lastMatched: false), HighRiskAlert(lastMatched: true)]

        let actual = records.map { $0.isMatchDue(false, at: now) }

        #expect(actual == [false, false, false])
    }

    @Test func aMatchThatTurnsTrueIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastMatched: false, lastMatchSent: nil)

        let actual = sut.isMatchDue(true, at: now)

        #expect(actual)
    }

    @Test func aMatchThatStaysTrueIsNotDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastMatched: true, lastMatchSent: now.addingTimeInterval(-3 * 24 * 3_600))

        let actual = sut.isMatchDue(true, at: now)

        #expect(!actual)
    }

    @Test func aMatchASecondUnderADayAfterTheLastAlertIsNotDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastMatched: false, lastMatchSent: now.addingTimeInterval(-24 * 3_600 + 1))

        let actual = sut.isMatchDue(true, at: now)

        #expect(!actual)
    }

    @Test func aMatchADayAfterTheLastAlertIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastMatched: false, lastMatchSent: now.addingTimeInterval(-24 * 3_600))

        let actual = sut.isMatchDue(true, at: now)

        #expect(actual)
    }

    @Test func aMatchAlertSentAfterNowCountsAsWithinTheDay() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastMatched: false, lastMatchSent: now.addingTimeInterval(3_600))

        let actual = sut.isMatchDue(true, at: now)

        #expect(!actual)
    }

    // The two alerts' days are apart: a high risk notified a minute ago holds back no match.
    @Test func aHighRiskAlertJustSentHoldsBackNoMatch() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .high, lastSent: now.addingTimeInterval(-60))

        let actual = sut.isMatchDue(true, at: now)

        #expect(actual)
    }

    @Test func recordingAMatchSentKeepsItAndTheTimeAndTheLevelsRecord() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let lastSent = now.addingTimeInterval(-5 * 24 * 3_600)
        let sut = HighRiskAlert(lastLevel: .moderate, lastSent: lastSent, lastMatched: false, lastMatchSent: nil)
        let expected = HighRiskAlert(lastLevel: .moderate, lastSent: lastSent, lastMatched: true, lastMatchSent: now)

        let actual = sut.recordingMatch(true, at: now, sent: true)

        #expect(actual == expected)
    }

    @Test func recordingAMatchNotSentKeepsTheLastMatchAlertsTime() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let matchSent = now.addingTimeInterval(-2 * 3_600)
        let sut = HighRiskAlert(lastMatched: true, lastMatchSent: matchSent)
        let expected = HighRiskAlert(lastMatched: false, lastMatchSent: matchSent)

        let actual = sut.recordingMatch(false, at: now, sent: false)

        #expect(actual == expected)
    }

    // A record kept before matches had alerts holds neither field, and reads with none.
    @Test func aRecordKeptBeforeTheMatchAlertReadsWithNone() throws {
        let json = Data(#"{"lastLevel":"high","lastSent":0}"#.utf8)
        let expected = HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSinceReferenceDate: 0))

        let actual = try JSONDecoder().decode(HighRiskAlert.self, from: json)

        #expect(actual == expected)
    }
}
