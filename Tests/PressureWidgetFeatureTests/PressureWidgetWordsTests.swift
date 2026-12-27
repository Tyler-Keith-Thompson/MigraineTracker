import Foundation
import MigraineLog
import MigrainePrediction
import Testing
import WatchTransfer
@testable import PressureWidgetFeature

// Each face's symbol and words, and VoiceOver's sentence, for every trend, level, an old report and none,
// written out by hand in US English. The arrows as characters are ↗ U+2197, → U+2192, ↘ U+2198 and
// ↓ U+2193, the slanted ones followed by U+FE0E, which keeps them from being emoji.
@Suite
struct PressureWidgetWordsTests {
    @Test(arguments: [
        (1.0, "arrow.up.right", "Pressure rising", "Pressure rising"),
        (0.0, "arrow.right", "Pressure steady", "Pressure steady"),
        (-1.0, "arrow.down.right", "Pressure falling", "Pressure falling"),
        (-2.0, "arrow.down", "Pressure falling fast", "Pressure falling")
    ])
    func withoutARiskEveryFaceNamesThePressureBesideItsArrow(change: Double, symbol: String, phrase: String, corner: String) {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: now,
            threeHourChange: Measurement(value: change, unit: .hectopascals),
            unit: .hectopascals
        )

        let actual = PressureWidgetLabel(
            PressureWidgetEntry(date: now, report: report),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )

        #expect(actual.faceSymbolName == symbol)
        #expect(actual.faceCaption == "Pressure")
        #expect(actual.cornerLine == corner)
        #expect(actual.trendSymbolName == symbol)
        #expect(actual.trend == phrase)
        #expect(actual.line == phrase)
        #expect(actual.accessibilityLabel == phrase)
    }

    @Test(arguments: try [
        (PainKind.migraine, "Pressure falling fast. High migraine risk for the next 24 hours"),
        (.jointPain(nil), "Pressure falling fast. High joint pain risk for the next 24 hours"),
        (.other(name: PainName("sinus pain")), "Pressure falling fast. High sinus pain risk for the next 24 hours")
    ])
    func theSpokenRiskNamesTheMainKind(kind: PainKind, expectedLabel: String) {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: now,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high,
            mainKind: kind
        )

        let actual = PressureWidgetLabel(
            PressureWidgetEntry(date: now, report: report),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )

        #expect(actual.accessibilityLabel == expectedLabel)
        #expect(actual.risk == "High risk")
    }

    @Test(arguments: [
        (RiskLevel.low, "checkmark.circle", "Low risk", "Low risk", "Low migraine risk for the next 24 hours"),
        (.moderate, "exclamationmark.circle", "Moderate risk", "Moderate", "Moderate migraine risk for the next 24 hours"),
        (.high, "exclamationmark.triangle.fill", "High risk", "High risk", "High migraine risk for the next 24 hours")
    ])
    func aRiskIsTheOneThingTheRoundFacesShow(level: RiskLevel, symbol: String, words: String, caption: String, spoken: String) {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: now,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: level
        )
        let expectedLine = "Pressure \u{2193} · \(words)"
        let expectedLabel = "Pressure falling fast. \(spoken)"

        let actual = PressureWidgetLabel(
            PressureWidgetEntry(date: now, report: report),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )

        #expect(actual.faceSymbolName == symbol)
        #expect(actual.faceCaption == caption)
        #expect(actual.cornerLine == words)
        #expect(actual.risk == words)
        #expect(actual.trend == "Pressure falling fast")
        #expect(actual.line == expectedLine)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    @Test(arguments: [(1.0, "\u{2197}\u{FE0E}"), (0.0, "\u{2192}"), (-1.0, "\u{2198}\u{FE0E}"), (-2.0, "\u{2193}")])
    func theInlineFacesArrowStandsAfterThePressureBesideARisk(change: Double, arrow: String) {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: now,
            threeHourChange: Measurement(value: change, unit: .hectopascals),
            unit: .hectopascals,
            risk: .moderate
        )
        let expected = "Pressure \(arrow) · Moderate risk"

        let actual = PressureWidgetLabel(
            PressureWidgetEntry(date: now, report: report),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        ).line

        #expect(actual == expected)
    }

    @Test func withNoTrendAndNoRiskEveryFaceSaysThereIsNoTrendYet() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: now,
            threeHourChange: nil,
            unit: .hectopascals
        )
        let expected = PressureWidgetLabel(
            trendSymbolName: nil,
            tone: .calm,
            trend: "No pressure trend yet",
            change: nil,
            risk: nil,
            riskLevel: nil,
            age: nil,
            faceSymbolName: nil,
            faceTone: .calm,
            faceCaption: "No trend yet",
            cornerLine: "No trend yet",
            line: "No pressure trend yet",
            accessibilityLabel: "No pressure trend yet"
        )

        let actual = PressureWidgetLabel(
            PressureWidgetEntry(date: now, report: report),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )

        #expect(actual == expected)
    }

    @Test func anOldReportShowsAClockOverItsAgeInPlaceOfItsRisk() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: now.addingTimeInterval(-4 * 3_600),
            threeHourChange: Measurement(value: -1, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high
        )
        let expectedLine = "Pressure \u{2198}\u{FE0E} · 4 hours ago"
        let expectedLabel = "Pressure falling, from 4 hours ago. High migraine risk for the next 24 hours"

        let actual = PressureWidgetLabel(
            PressureWidgetEntry(date: now, report: report),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )

        #expect(actual.faceSymbolName == "clock")
        #expect(actual.faceCaption == "4h")
        #expect(actual.cornerLine == "4 hours ago")
        #expect(actual.line == expectedLine)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    @Test func anOldReportWithoutATrendSaysHowOldThePressureIs() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: now.addingTimeInterval(-4 * 3_600),
            threeHourChange: nil,
            unit: .hectopascals
        )
        let expectedLine = "Pressure from 4 hours ago"
        let expectedLabel = "No pressure trend yet, from 4 hours ago"

        let actual = PressureWidgetLabel(
            PressureWidgetEntry(date: now, report: report),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )

        #expect(actual.faceSymbolName == "clock")
        #expect(actual.faceCaption == "4h")
        #expect(actual.cornerLine == "4 hours ago")
        #expect(actual.line == expectedLine)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    // Without color: what each round face shows, as its symbol and words together, for each thing it can
    // show. The corner's words are the same for both falls, whose arrows differ.
    @Test func everyStateOfTheRoundFacesDiffersWithoutItsColor() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let changes: [Double?] = [1, 0, -1, -2, nil]
        let trends = changes.map { change in
            PressureReport(
                pressure: Measurement(value: 1_008, unit: .hectopascals),
                timestamp: now,
                threeHourChange: change.map { Measurement(value: $0, unit: .hectopascals) },
                unit: .hectopascals
            )
        }
        let risks = RiskLevel.allCases.map { level in
            PressureReport(
                pressure: Measurement(value: 1_008, unit: .hectopascals),
                timestamp: now,
                threeHourChange: nil,
                unit: .hectopascals,
                risk: level
            )
        }
        let old = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: now.addingTimeInterval(-4 * 3_600),
            threeHourChange: nil,
            unit: .hectopascals
        )
        let reports: [PressureReport?] = trends + risks + [old, nil]

        let labels = reports.map { report in
            PressureWidgetLabel(
                PressureWidgetEntry(date: now, report: report),
                locale: Locale(identifier: "en_US"),
                calendar: Calendar(identifier: .gregorian)
            )
        }
        let circular = Set(labels.map { [$0.faceSymbolName, $0.faceCaption] })
        let corner = Set(labels.map { [$0.faceSymbolName, $0.cornerLine] })

        #expect(circular.count == reports.count)
        #expect(corner.count == reports.count)
    }
}
