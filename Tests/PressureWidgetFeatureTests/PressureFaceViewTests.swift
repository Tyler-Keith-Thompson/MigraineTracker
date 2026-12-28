// The faces as ViewInspector reads them. The corner face is the watch's alone, and swift-snapshot-
// testing draws no images on watchOS, so these tests pin it, and the other faces beside it, in the
// watch simulator; PressureWidgetFeatureSnapshotTests pins how the others look, in the iOS simulator.
// The corner's curved line is WidgetKit's `widgetLabel`, whose content ViewInspector can't reach, so its
// view is tested alone; its words are the label's `cornerLines`, which PressureWidgetWordsTests pins.
#if os(watchOS)
import Foundation
import MigrainePrediction
import SwiftUI
import Testing
import ViewInspector
@testable import PressureWidgetFeature

@MainActor
@Suite
struct PressureFaceViewTests {
    @Test func theCornersLinePicksTheFirstWordingThatFits() throws {
        let lines = ["Pressure falling", "Pressure down", "Pressure"]
        let sut = PressureCornerLine(lines: lines)

        let actual = try sut.inspect().viewThatFits().findAll(ViewType.Text.self).map { try $0.string() }

        #expect(actual == lines)
    }

    @Test func theCornerFaceShowsTheRisksSymbolInItsColorAndReadsBothAsOneSentence() throws {
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.up.right",
            tone: .calm,
            trend: "Pressure rising",
            change: nil,
            risk: "High risk",
            riskLevel: .high,
            age: nil,
            faceSymbolName: "exclamationmark.triangle.fill",
            faceTone: .strong,
            faceCaption: "High risk",
            cornerLines: ["High risk"],
            line: "Pressure \u{2197}\u{FE0E} · High risk",
            accessibilityLabel: "Pressure rising. High migraine risk for the next 24 hours"
        )
        let expectedSymbol = "exclamationmark.triangle.fill"
        let expectedColor = Color.widgetSignal
        let expectedLabel = "Pressure rising. High migraine risk for the next 24 hours"
        let sut = PressureCornerView(label: label)

        let symbol = try sut.inspect().find(ViewType.Image.self)
        let actualSymbol = try symbol.actualImage().name()
        let actualColor = try symbol.foregroundStyleShapeStyle(Color.self)
        let actualLabel = try sut.inspect().zStack().accessibilityLabel().string()

        #expect(actualSymbol == expectedSymbol)
        #expect(actualColor == expectedColor)
        #expect(actualLabel == expectedLabel)
    }

    @Test func theCornerFaceShowsAClockInThePrimaryColorOnceTheReportIsOld() throws {
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.down.right",
            tone: .notable,
            trend: "Pressure falling",
            change: nil,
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
        let expectedSymbol = "clock"
        let expectedColor = Color.primary
        let expectedLabel = "Pressure falling, from 4 hours ago. Low migraine risk for the next 24 hours"
        let sut = PressureCornerView(label: label)

        let symbol = try sut.inspect().find(ViewType.Image.self)
        let actualSymbol = try symbol.actualImage().name()
        let actualColor = try symbol.foregroundStyleShapeStyle(Color.self)
        let actualLabel = try sut.inspect().zStack().accessibilityLabel().string()

        #expect(actualSymbol == expectedSymbol)
        #expect(actualColor == expectedColor)
        #expect(actualLabel == expectedLabel)
    }

    @Test func theCornerFaceShowsAPlaceholderBeforeAnyReport() throws {
        let label = PressureWidgetLabel(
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
        let expectedLabel = "No pressure from your iPhone yet"
        let sut = PressureCornerView(label: label)

        let placeholder = try sut.inspect().find(text: "--")
        let actualLabel = try sut.inspect().zStack().accessibilityLabel().string()

        #expect(throws: (any Error).self) { try sut.inspect().find(ViewType.Image.self) }
        #expect(try placeholder.string() == "--")
        #expect(actualLabel == expectedLabel)
    }

    @Test func theRectangularFaceShowsTheTrendItsAgeOnceOldAndTheRisk() throws {
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.down.right",
            tone: .notable,
            trend: "Pressure falling",
            change: nil,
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
        let expectedTexts = ["Pressure falling", "4 hours ago", "Low risk"]
        let expectedSymbol = "arrow.down.right"
        let expectedLabel = "Pressure falling, from 4 hours ago. Low migraine risk for the next 24 hours"
        let sut = PressureRectangularView(label: label)

        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let actualSymbol = try sut.inspect().find(ViewType.Image.self).actualImage().name()
        let actualLabel = try sut.inspect().vStack().accessibilityLabel().string()

        #expect(actualTexts == expectedTexts)
        #expect(actualSymbol == expectedSymbol)
        #expect(actualLabel == expectedLabel)
    }

    @Test func theRectangularFaceShowsTheChangeUnderTheTrendWhileTheReportIsFresh() throws {
        let label = PressureWidgetLabel(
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
        let expectedTexts = ["Pressure falling fast", "-2.4 hPa in 3 h", "High risk"]
        let expectedSymbols = ["arrow.down", "exclamationmark.triangle.fill"]
        let sut = PressureRectangularView(label: label)

        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let actualSymbols = try sut.inspect().findAll(ViewType.Image.self).map { try $0.actualImage().name() }

        #expect(actualTexts == expectedTexts)
        #expect(actualSymbols == expectedSymbols)
    }

    @Test func theCircularFaceShowsTheRiskAloneWhenThereIsOne() throws {
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.up.right",
            tone: .calm,
            trend: "Pressure rising",
            change: nil,
            risk: "Moderate risk",
            riskLevel: .moderate,
            age: nil,
            faceSymbolName: "exclamationmark.circle",
            faceTone: .notable,
            faceCaption: "Moderate",
            cornerLines: ["Moderate risk"],
            line: "Pressure \u{2197}\u{FE0E} · Moderate risk",
            accessibilityLabel: "Pressure rising. Moderate migraine risk for the next 24 hours"
        )
        let expectedTexts = ["Moderate"]
        let expectedSymbol = "exclamationmark.circle"
        let expectedLabel = "Pressure rising. Moderate migraine risk for the next 24 hours"
        let sut = PressureCircularView(label: label)

        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let actualSymbol = try sut.inspect().find(ViewType.Image.self).actualImage().name()
        let actualLabel = try sut.inspect().zStack().accessibilityLabel().string()

        #expect(actualTexts == expectedTexts)
        #expect(actualSymbol == expectedSymbol)
        #expect(actualLabel == expectedLabel)
    }

    @Test(arguments: [(RiskLevel.low, "Low risk", "checkmark.circle"), (.high, "High risk", "exclamationmark.triangle.fill")])
    func theCircularFaceNamesTheRiskUnderItsSymbol(level: RiskLevel, words: String, symbolName: String) throws {
        let spoken = "Pressure rising. \(level.word) migraine risk for the next 24 hours"
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.up.right",
            tone: .calm,
            trend: "Pressure rising",
            change: nil,
            risk: words,
            riskLevel: level,
            age: nil,
            faceSymbolName: symbolName,
            faceTone: level.tone,
            faceCaption: words,
            cornerLines: [words],
            line: "Pressure \u{2197}\u{FE0E} · \(words)",
            accessibilityLabel: spoken
        )
        let expectedTexts = [words]
        let expectedSymbols = [symbolName]
        let sut = PressureCircularView(label: label)

        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let actualSymbols = try sut.inspect().findAll(ViewType.Image.self).map { try $0.actualImage().name() }
        let actualLabel = try sut.inspect().zStack().accessibilityLabel().string()

        #expect(actualTexts == expectedTexts)
        #expect(actualSymbols == expectedSymbols)
        #expect(actualLabel == spoken)
    }

    @Test func theCircularFaceShowsTheArrowOverThePressureWithoutARisk() throws {
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.up.right",
            tone: .calm,
            trend: "Pressure rising",
            change: nil,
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
        let expectedTexts = ["Pressure"]
        let expectedSymbols = ["arrow.up.right"]
        let sut = PressureCircularView(label: label)

        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let actualSymbols = try sut.inspect().findAll(ViewType.Image.self).map { try $0.actualImage().name() }

        #expect(actualTexts == expectedTexts)
        #expect(actualSymbols == expectedSymbols)
    }

    @Test func theCircularFaceShowsAPlaceholderBeforeAnyReport() throws {
        let label = PressureWidgetLabel(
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
        let expectedTexts = ["--"]
        let expectedLabel = "No pressure from your iPhone yet"
        let sut = PressureCircularView(label: label)

        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let actualLabel = try sut.inspect().zStack().accessibilityLabel().string()

        #expect(throws: (any Error).self) { try sut.inspect().find(ViewType.Image.self) }
        #expect(actualTexts == expectedTexts)
        #expect(actualLabel == expectedLabel)
    }

    @Test func theInlineFaceShowsOneLine() throws {
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.right",
            tone: .calm,
            trend: "Pressure steady",
            change: nil,
            risk: "High risk",
            riskLevel: .high,
            age: nil,
            faceSymbolName: "exclamationmark.triangle.fill",
            faceTone: .strong,
            faceCaption: "High risk",
            cornerLines: ["High risk"],
            line: "Pressure \u{2192} · High risk",
            accessibilityLabel: "Pressure steady. High migraine risk for the next 24 hours"
        )
        let expectedTexts = ["Pressure \u{2192} · High risk"]
        let expectedLabel = "Pressure steady. High migraine risk for the next 24 hours"
        let sut = PressureInlineView(label: label)

        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let actualLabel = try sut.inspect().text().accessibilityLabel().string()

        #expect(actualTexts == expectedTexts)
        #expect(actualLabel == expectedLabel)
    }
}
#endif
