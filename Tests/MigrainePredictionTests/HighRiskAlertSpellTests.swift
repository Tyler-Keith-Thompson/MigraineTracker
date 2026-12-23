import Foundation
import Testing
@testable import MigrainePrediction

// A spell of high risk is asked about once, at its first risk every rule allows; the rules put the
// question off rather than cancel it. Dec 15, 2026 in GMT; 1_797_379_200 is its midnight.
@Suite
struct HighRiskAlertSpellTests {
    // Scenario A: high at 01:00 too early to tell (in the quiet hours, so the service records it
    // without asking), still high at 09:00 at an early sign.
    @Test func aSpellTooEarlyToTellWhenItTurnedHighIsAskedAboutOnceItIsAnEarlySign() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let one = midnight.addingTimeInterval(3_600)
        let nine = midnight.addingTimeInterval(9 * 3_600)
        let turned = HighRiskAlert(lastLevel: .low)
        let heldBack = turned.isDue(for: .high, certainty: .tooEarlyToTell, at: one, lastEntryStart: nil)
        let sut = turned.recording(.high, at: one, sent: false)

        let actual = sut.isDue(for: .high, certainty: .earlySign, at: nine, lastEntryStart: nil)

        #expect(!heldBack)
        #expect(actual)
    }

    // Scenario B: high at 18:00, 8 hours after an entry at 10:00, still high at 22:30 with no quiet
    // hours: the 12 hours after the entry have passed.
    @Test func aSpellHeldBackByAnEntryIsAskedAboutOnceTwelveHoursHavePassed() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entry = midnight.addingTimeInterval(10 * 3_600)
        let eighteen = midnight.addingTimeInterval(18 * 3_600)
        let halfPastTen = midnight.addingTimeInterval(22.5 * 3_600)
        let turned = HighRiskAlert(lastLevel: .moderate)
        let heldBack = turned.isDue(for: .high, certainty: .strongPattern, at: eighteen, lastEntryStart: entry)
        let sut = turned.recording(.high, at: eighteen, sent: false)

        let actual = sut.isDue(for: .high, certainty: .strongPattern, at: halfPastTen, lastEntryStart: entry)

        #expect(!heldBack)
        #expect(actual)
    }

    @Test func aSpellAskedAboutIsNotAskedAboutAgain() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low).recording(.high, at: midnight, sent: true)

        let actual = sut.isDue(for: .high, certainty: .strongPattern, at: midnight.addingTimeInterval(3 * 24 * 3_600), lastEntryStart: nil)

        #expect(!actual)
    }

    @Test func aSpellThatEndsLetsTheNextBeAskedAbout() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .low)
            .recording(.high, at: midnight, sent: true)
            .recording(.moderate, at: midnight.addingTimeInterval(2 * 24 * 3_600), sent: false)

        let actual = sut.isDue(for: .high, certainty: .strongPattern, at: midnight.addingTimeInterval(3 * 24 * 3_600), lastEntryStart: nil)

        #expect(actual)
    }

    @Test func aSpellAskedAboutStaysAskedAboutWhileItStaysHigh() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = HighRiskAlert(lastLevel: .high, sentThisSpell: true, lastSent: midnight)

        let actual = HighRiskAlert(lastLevel: .low)
            .recording(.high, at: midnight, sent: true)
            .recording(.high, at: midnight.addingTimeInterval(3_600), sent: false)

        #expect(actual == expected)
    }

    @Test func aRiskThatIsNotHighLeavesNoSpellAskedAbout() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)

        let actual = HighRiskAlert(lastLevel: .high, sentThisSpell: true).recording(.moderate, at: midnight, sent: true).sentThisSpell

        #expect(!actual)
    }

    // A stored record that says its spell was asked about but whose last level wasn't high, as one
    // can't be made by recording, starts a spell when the risk turns high.
    @Test func aRiskTurningHighStartsASpellWhateverTheRecordSaid() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = HighRiskAlert(lastLevel: .moderate, sentThisSpell: true)

        let due = sut.isDue(for: .high, certainty: .strongPattern, at: midnight, lastEntryStart: nil)
        let recorded = sut.recording(.high, at: midnight, sent: false).sentThisSpell

        #expect(due)
        #expect(!recorded)
    }

    // A record kept before spells were tracked asked only as the risk turned high, so one whose last
    // level was high reads as asked about, and writes as it did.
    @Test func aRecordWithoutASpellReadsAsAskedAboutWhenItsLastLevelWasHigh() throws {
        let json = Data(#"{"lastLevel":"high"}"#.utf8)
        let expected = true

        let actual = try JSONDecoder().decode(HighRiskAlert.self, from: json).sentThisSpell

        #expect(actual == expected)
    }

    @Test func aRecordWithoutASpellReadsAsNotAskedAboutWhenItsLastLevelWasNotHigh() throws {
        let json = Data(#"{"lastLevel":"moderate"}"#.utf8)

        let actual = try JSONDecoder().decode(HighRiskAlert.self, from: json).sentThisSpell

        #expect(!actual)
    }

    @Test func aSpellHeldBackReadsBackAsItWasWritten() throws {
        let expected = HighRiskAlert(lastLevel: .high, sentThisSpell: false)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let expectedJSON = #"{"lastLevel":"high","sentThisSpell":false}"#

        let data = try encoder.encode(expected)
        let actual = try JSONDecoder().decode(HighRiskAlert.self, from: data)

        #expect(actual == expected)
        #expect(String(bytes: data, encoding: .utf8) == expectedJSON)
    }

    // An hour that stays high after an episode started would count as a prediction no entry follows.
    @Test func noPredictionIsRecordedInTheDayAfterAnEntryStarted() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let now = midnight.addingTimeInterval(14 * 3_600 + 30 * 60)
        let entry = now.addingTimeInterval(-24 * 3_600 + 1)

        let actual = HighRiskAlert().recordingPrediction(at: midnight.addingTimeInterval(14 * 3_600), madeAt: now, lastEntryStart: entry).predictions

        #expect(actual.hours.isEmpty)
    }

    @Test func aPredictionIsRecordedADayAfterAnEntryStarted() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let now = midnight.addingTimeInterval(14 * 3_600 + 30 * 60)
        let hour = midnight.addingTimeInterval(14 * 3_600)
        let expected = [hour]

        let actual = HighRiskAlert().recordingPrediction(at: hour, madeAt: now, lastEntryStart: now.addingTimeInterval(-24 * 3_600)).predictions.hours

        #expect(actual == expected)
    }

    @Test func anEntryStartingAfterNowHoldsNoPredictionBack() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let now = midnight.addingTimeInterval(14 * 3_600 + 30 * 60)
        let hour = midnight.addingTimeInterval(14 * 3_600)
        let expected = [hour]

        let actual = HighRiskAlert().recordingPrediction(at: hour, madeAt: now, lastEntryStart: now.addingTimeInterval(1)).predictions.hours

        #expect(actual == expected)
    }

    @Test func anEntryStartingAtNowHoldsThePredictionBack() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let now = midnight.addingTimeInterval(14 * 3_600 + 30 * 60)

        let actual = HighRiskAlert().recordingPrediction(at: midnight.addingTimeInterval(14 * 3_600), madeAt: now, lastEntryStart: now).predictions

        #expect(actual.hours.isEmpty)
    }
}
