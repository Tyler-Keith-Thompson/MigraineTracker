import Foundation
import MigrainePrediction
import Testing
import WatchTransfer
@testable import PressureWidgetFeature

// What the complications show and speak, worked by hand, in US English in UTC. Each entry is for
// 2026-12-15T15:00Z, 1_797_346_800; a report's age is the entry's date less its timestamp.
@Suite
struct PressureWidgetLabelTests {
    @Test func beforeAnyReportEveryFaceShowsAPlaceholder() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: nil)
        let expected = PressureWidgetLabel(
            trendSymbolName: nil,
            tone: .calm,
            trend: "--",
            change: nil,
            risk: nil,
            riskLevel: nil,
            age: nil,
            faceSymbolName: nil,
            faceTone: .calm,
            faceCaption: nil,
            cornerLines: ["--"],
            line: "--",
            accessibilityLabel: "No pressure from your iPhone yet"
        )

        let actual = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        #expect(actual == expected)
    }

    @Test func aFreshReportShowsItsTrendAndItsRisk() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3_600),
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let expected = PressureWidgetLabel(
            trendSymbolName: "arrow.down",
            tone: .strong,
            trend: "Pressure falling fast",
            change: "-2.4 hPa in 3 h",
            risk: "High risk",
            riskLevel: .high,
            age: nil,
            faceSymbolName: "exclamationmark.triangle.fill",
            faceTone: .strong,
            faceCaption: "High risk",
            cornerLines: ["High risk"],
            line: "Pressure \u{2193} · High risk",
            accessibilityLabel: "Pressure falling fast. High migraine risk for the next 24 hours"
        )

        let actual = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        #expect(actual == expected)
    }

    @Test func aReportWithoutARiskShowsTheTrendAlone() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_020, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800),
            threeHourChange: Measurement(value: 1.5, unit: .hectopascals),
            unit: .inchesOfMercury
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let expected = PressureWidgetLabel(
            trendSymbolName: "arrow.up.right",
            tone: .calm,
            trend: "Pressure rising",
            change: "+0.04 inHg in 3 h",
            risk: nil,
            riskLevel: nil,
            age: nil,
            faceSymbolName: "arrow.up.right",
            faceTone: .calm,
            faceCaption: "Pressure",
            cornerLines: ["Pressure rising", "Pressure up", "Pressure"],
            line: "Pressure rising",
            accessibilityLabel: "Pressure rising"
        )

        let actual = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        #expect(actual == expected)
    }

    @Test func aReportWithoutAChangeSaysThereIsNoTrendYet() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800),
            threeHourChange: nil,
            unit: .hectopascals,
            risk: .moderate
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let expected = PressureWidgetLabel(
            trendSymbolName: nil,
            tone: .calm,
            trend: "No pressure trend yet",
            change: nil,
            risk: "Moderate risk",
            riskLevel: .moderate,
            age: nil,
            faceSymbolName: "exclamationmark.circle",
            faceTone: .notable,
            faceCaption: "Moderate",
            cornerLines: ["Moderate risk"],
            line: "Moderate risk",
            accessibilityLabel: "No pressure trend yet. Moderate migraine risk for the next 24 hours"
        )

        let actual = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        #expect(actual == expected)
    }

    @Test func aReportOlderThanThreeHoursSaysHowOld() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 4 * 3_600),
            threeHourChange: Measurement(value: -1.2, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let expected = PressureWidgetLabel(
            trendSymbolName: "arrow.down.right",
            tone: .notable,
            trend: "Pressure falling",
            change: "-1.2 hPa in 3 h",
            risk: "Low risk",
            riskLevel: .low,
            age: "4 hours ago",
            faceSymbolName: "clock",
            faceTone: .calm,
            faceCaption: "4h",
            cornerLines: ["4 hours ago"],
            line: "Pressure \u{2198}\u{FE0E} · 4 hours ago",
            accessibilityLabel: "Pressure falling, from 4 hours ago. Low migraine risk for the next 24 hours"
        )

        let actual = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        #expect(actual == expected)
    }

    @Test func aReportExactlyThreeHoursOldIsNotOldYet() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3 * 3_600),
            threeHourChange: Measurement(value: 0.2, unit: .hectopascals),
            unit: .hectopascals
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let expectedLine = "Pressure steady"

        let actual = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        #expect(actual.age == nil)
        #expect(actual.line == expectedLine)
    }

    @Test func aReportASecondPastThreeHoursIsOld() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3 * 3_600 - 1),
            threeHourChange: Measurement(value: 0.2, unit: .hectopascals),
            unit: .hectopascals
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let expectedAge = "3 hours ago"
        let expectedCaption = "3h"

        let actual = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        #expect(actual.age == expectedAge)
        #expect(actual.faceCaption == expectedCaption)
        #expect(actual.faceSymbolName == "clock")
    }

    @Test func aReportDaysOldSaysItInDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 2 * 86_400),
            threeHourChange: nil,
            unit: .hectopascals
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let expectedAge = "2 days ago"
        let expectedCaption = "2d"

        let actual = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        #expect(actual.age == expectedAge)
        #expect(actual.faceCaption == expectedCaption)
    }
}
