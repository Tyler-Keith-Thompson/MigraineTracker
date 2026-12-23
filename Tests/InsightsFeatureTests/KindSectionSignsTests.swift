import BarometerService
import Foundation
import InsightsModule
import MigraineLog
import PressureHistory
import SwiftUI
import Testing
import TrainingSetModule
import ViewInspector
@testable import InsightsFeature

// One kind's section, as the screen shows it once the summary is worked out: the insights are the
// real ones, read from a history, and the summary left out, as the model leaves it when the weather
// around the latest episodes says nothing the rare events don't.
@MainActor
@Suite(.serialized)
struct KindSectionSignsTests {
    // One migraine two days ago, at 02:20, and a headache long before, with every hour of the
    // weather from the 82 days before now: the pressure 8 hPa lower from midnight to 06:00 every
    // eighth day, the migraine's among them. The falls over a day and in 3 hours before it are rare on
    // its ordinary days, so the early look holds signs; with no summary over them, they show under "Your latest migraine" with how sure,
    // rather than closed under "Also before them".
    @Test func withoutASummaryTheEarlySignsShowWithoutOpeningAnything() throws {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
        let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
        let start = Date(timeIntervalSince1970: today - 2 * 86_400 + 2 * 3_600 + 1_200)
        let history: [PressureHistoryEntry] = (0 ... 1_983).map { hoursBefore in
            let hour = lastHour - Double(hoursBefore)
            let low = Int(hour / 24) % 8 == 0 && Int(hour) % 24 < 6
            return .reading(
                PressureReading(
                    pressure: Measurement(value: low ? 1_005 : 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: hour * 3_600),
                    source: .weather
                )
            )
        }
        let hours = Date(timeIntervalSince1970: (lastHour - 1_983) * 3_600) ..< now
        let examples = try TrainingSet(entries: history, migraineStarts: [], hours: hours).examples
        // A headache logged long before, outside the history: the person has logged since then, so the
        // days before the migraine are ordinary ones.
        let entries = [MigraineEntry(start: start), MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
        let kinds = try KindInsights.analyzing(entries, examples: examples, calendar: TrainingSet.gregorianInGMT, now: now)
        let kind = try #require(kinds.first { $0.category == PainKind.migraine.category })
        let look = try #require(kind.insights.earlyLook)
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        let expectedSentences = look.signs.map { sign in InsightsCopy.earlySign(sign, in: look, kind: .migraine, units: units) }
        let expectedCertainty = "How sure: too early to tell; 1 migraine is not a pattern."
        try #require(!expectedSentences.isEmpty)
        let sut = KindSection(kind: kind, showsName: false, units: units, opened: .constant([]))

        let inspected = try sut.inspect()
        let cards = try inspected.find(viewWithAccessibilityIdentifier: "latestSigns").findAll(PatternCard.self)
        let actualSentences = try cards.map { card in try card.find(ViewType.Text.self).string() }
        let actualCertainties = try cards.map { card in try card.find(CertaintyLabel.self).find(ViewType.Text.self).string() }
        let actualAlsoBefore = inspected.findAll(where: { (try? $0.accessibilityIdentifier()) == "alsoBefore" }).count

        #expect(actualSentences == expectedSentences)
        #expect(actualCertainties == Array(repeating: expectedCertainty, count: expectedSentences.count))
        #expect(actualAlsoBefore == 0)
    }
}
