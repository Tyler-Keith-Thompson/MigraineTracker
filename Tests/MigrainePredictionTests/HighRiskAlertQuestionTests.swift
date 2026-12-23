import Foundation
import Testing
@testable import MigrainePrediction

// Dec 15, 2026 in GMT; 1_797_379_200 is its midnight.
@Suite
struct HighRiskAlertQuestionTests {
    @Test func aRiskTooEarlyToTellIsNotDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)

        let actual = HighRiskAlert().isDue(for: .high, certainty: .tooEarlyToTell, at: now, lastEntryStart: nil)

        #expect(!actual)
    }

    @Test func anEarlySignIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)

        let actual = HighRiskAlert().isDue(for: .high, certainty: .earlySign, at: now, lastEntryStart: nil)

        #expect(actual)
    }

    @Test func aHighRiskUnderTwelveHoursAfterAnEntryIsNotDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)

        let actual = HighRiskAlert().isDue(for: .high, certainty: .strongPattern, at: now, lastEntryStart: now.addingTimeInterval(-12 * 3_600 + 1))

        #expect(!actual)
    }

    @Test func aHighRiskTwelveHoursAfterAnEntryIsDue() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)

        let actual = HighRiskAlert().isDue(for: .high, certainty: .strongPattern, at: now, lastEntryStart: now.addingTimeInterval(-12 * 3_600))

        #expect(actual)
    }

    // An entry logged ahead, as a backdated one never is, holds nothing back.
    @Test func anEntryAfterNowHoldsNothingBack() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)

        let actual = HighRiskAlert().isDue(for: .high, certainty: .strongPattern, at: now, lastEntryStart: now.addingTimeInterval(3_600))

        #expect(actual)
    }

    @Test func theHigherPeakOfOneNightIsKept() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let quietSince = midnight.addingTimeInterval(-2 * 3_600)
        let higher = QuietPeak(hour: midnight.addingTimeInterval(2 * 3_600), probability: 0.6, quietSince: quietSince)
        let lower = QuietPeak(hour: midnight.addingTimeInterval(4 * 3_600), probability: 0.5, quietSince: quietSince)
        let expected = HighRiskAlert(quietPeak: higher)

        let actual = HighRiskAlert().recordingQuietPeak(higher).recordingQuietPeak(lower)

        #expect(actual == expected)
    }

    @Test func aPeakOfAnotherNightReplacesTheOneKept() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let lastNight = QuietPeak(
            hour: midnight.addingTimeInterval(-22 * 3_600),
            probability: 0.9,
            quietSince: midnight.addingTimeInterval(-26 * 3_600)
        )
        let tonight = QuietPeak(hour: midnight.addingTimeInterval(2 * 3_600), probability: 0.5, quietSince: midnight.addingTimeInterval(-2 * 3_600))
        let expected = HighRiskAlert(quietPeak: tonight)

        let actual = HighRiskAlert(quietPeak: lastNight).recordingQuietPeak(tonight)

        #expect(actual == expected)
    }

    private static let morningMinutes: [(Int, Bool)] = [(7 * 60 + 59, false), (8 * 60, true)]

    @Test(arguments: morningMinutes)
    func theMorningQuestionWaitsForTheQuietHoursToEnd(minute: Int, asks: Bool) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let peak = QuietPeak(hour: midnight.addingTimeInterval(2 * 3_600), probability: 0.6, quietSince: midnight.addingTimeInterval(-2 * 3_600))
        let sut = HighRiskAlert(lastLevel: .high, quietPeak: peak)
        let expected = asks ? peak.hour : nil

        let actual = sut.morningQuestion(
            at: midnight.addingTimeInterval(TimeInterval(minute * 60)),
            lastEntryStart: nil,
            quietHours: .standard,
            calendar: calendar
        )

        #expect(actual == expected)
    }

    // Quiet from 18:00, so an entry at 19:00 is overnight yet 13 hours before 08:00, past the 12 hours
    // after an entry that hold any question back.
    @Test func anEntryLoggedOvernightSkipsTheMorningQuestion() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let quietHours = try QuietHours(start: 18 * 60, end: 8 * 60)
        let peak = QuietPeak(hour: midnight.addingTimeInterval(2 * 3_600), probability: 0.6, quietSince: midnight.addingTimeInterval(-6 * 3_600))
        let sut = HighRiskAlert(quietPeak: peak)
        let eight = midnight.addingTimeInterval(8 * 3_600)
        let sevenInTheEvening = midnight.addingTimeInterval(-5 * 3_600)

        let actual = sut.morningQuestion(at: eight, lastEntryStart: sevenInTheEvening, quietHours: quietHours, calendar: calendar)
        let withoutTheEntry = sut.morningQuestion(at: eight, lastEntryStart: nil, quietHours: quietHours, calendar: calendar)

        #expect(actual == nil)
        #expect(withoutTheEntry == peak.hour)
    }

    @Test func aQuestionInTheDayBeforeSkipsTheMorningQuestion() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let peak = QuietPeak(hour: midnight.addingTimeInterval(2 * 3_600), probability: 0.6, quietSince: midnight.addingTimeInterval(-2 * 3_600))
        let sut = HighRiskAlert(lastSent: midnight.addingTimeInterval(-15 * 3_600), quietPeak: peak)

        let actual = sut.morningQuestion(at: midnight.addingTimeInterval(8 * 3_600), lastEntryStart: nil, quietHours: .standard, calendar: calendar)

        #expect(actual == nil)
    }

    @Test func aPeakADayOldIsNotAskedAbout() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let peak = QuietPeak(hour: midnight.addingTimeInterval(2 * 3_600), probability: 0.6, quietSince: midnight.addingTimeInterval(-2 * 3_600))
        let sut = HighRiskAlert(quietPeak: peak)

        // 10:00 the next day, after that morning's quiet hours, 32 hours after the peak.
        let actual = sut.morningQuestion(at: midnight.addingTimeInterval(34 * 3_600), lastEntryStart: nil, quietHours: .standard, calendar: calendar)

        #expect(actual == nil)
    }

    @Test func anEntryStartingAfterNowDoesNotSkipTheMorningQuestion() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = midnight.addingTimeInterval(2 * 3_600)
        let peak = QuietPeak(hour: expected, probability: 0.6, quietSince: midnight.addingTimeInterval(-2 * 3_600))
        let sut = HighRiskAlert(quietPeak: peak)
        let now = midnight.addingTimeInterval(8 * 3_600)

        let actual = sut.morningQuestion(at: now, lastEntryStart: now.addingTimeInterval(3_600), quietHours: .standard, calendar: calendar)

        #expect(actual == expected)
    }

    @Test func recordingALevelOrAMatchKeepsThePredictions() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = DayAheadPredictions().recording(now.addingTimeInterval(-3_600))
        let sut = HighRiskAlert(predictions: expected)

        let actual = sut.recording(.high, at: now, sent: true).recordingMatch(true, at: now, sent: true).predictions

        #expect(actual == expected)
    }

    @Test func noPeakAsksNothing() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)

        let actual = HighRiskAlert().morningQuestion(
            at: midnight.addingTimeInterval(8 * 3_600),
            lastEntryStart: nil,
            quietHours: .standard,
            calendar: calendar
        )

        #expect(actual == nil)
    }

    @Test func theMorningQuestionSentClearsThePeakAndCountsAsAQuestion() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let peak = QuietPeak(hour: midnight.addingTimeInterval(2 * 3_600), probability: 0.6, quietSince: midnight.addingTimeInterval(-2 * 3_600))
        let now = midnight.addingTimeInterval(8 * 3_600)
        let expected = HighRiskAlert(lastLevel: .high, lastSent: now)

        let actual = HighRiskAlert(lastLevel: .high, quietPeak: peak).recordingMorningQuestion(at: now, sent: true)

        #expect(actual == expected)
    }

    @Test func aMorningQuestionNotSentClearsThePeakAlone() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let peak = QuietPeak(hour: midnight.addingTimeInterval(2 * 3_600), probability: 0.6, quietSince: midnight.addingTimeInterval(-2 * 3_600))
        let lastSent = midnight.addingTimeInterval(-15 * 3_600)
        let expected = HighRiskAlert(lastSent: lastSent)

        let actual = HighRiskAlert(
            lastSent: lastSent,
            quietPeak: peak
        ).recordingMorningQuestion(at: midnight.addingTimeInterval(8 * 3_600), sent: false)

        #expect(actual == expected)
    }

    @Test func aPredictionRecordedKeepsTheRestOfTheRecord() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = HighRiskAlert(lastLevel: .high, lastSent: now, predictions: DayAheadPredictions(hours: [now]))

        let actual = HighRiskAlert(lastLevel: .high, lastSent: now).recordingPrediction(at: now, madeAt: now, lastEntryStart: nil)

        #expect(actual == expected)
    }

    @Test func aRecordWithAPeakAndPredictionsReadsBackAsItWasWritten() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = HighRiskAlert(
            lastLevel: .high,
            lastSent: midnight,
            lastMatched: true,
            lastMatchSent: midnight,
            quietPeak: QuietPeak(hour: midnight, probability: 0.4, quietSince: midnight.addingTimeInterval(-3_600)),
            predictions: DayAheadPredictions(hours: [midnight])
        )

        let actual = try JSONDecoder().decode(HighRiskAlert.self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    // A record with no peak and no predictions writes as one did before them.
    @Test func aRecordWithoutPredictionsWritesNoneOfTheirFields() throws {
        let expected = #"{"lastLevel":"high","lastSent":0}"#
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let record = HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSinceReferenceDate: 0))

        let actual = String(bytes: try encoder.encode(record), encoding: .utf8)

        #expect(actual == expected)
    }
}
