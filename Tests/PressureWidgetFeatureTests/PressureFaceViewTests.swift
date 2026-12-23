// The faces as ViewInspector reads them. The corner face is the watch's alone, and swift-snapshot-
// testing draws no images on watchOS, so these tests pin it, and the other faces beside it, in the
// watch simulator; PressureWidgetFeatureSnapshotTests pins how the others look, in the iOS simulator.
// The corner's curved line is WidgetKit's `widgetLabel`, whose content ViewInspector can't reach; its
// words are the label's `line`, which PressureWidgetLabelTests pins.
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
    @Test func theCornerFaceShowsTheTrendsArrowAndReadsAsOneSentence() throws {
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.down.circle.fill",
            tone: .strong,
            trend: "Falling fast",
            change: nil,
            risk: "High risk",
            riskLevel: .high,
            age: nil,
            faceSymbolName: "arrow.down.circle.fill",
            faceCaption: "High",
            line: "Falling fast · High risk",
            accessibilityLabel: "Pressure falling fast. High migraine risk for the next 24 hours"
        )
        let expectedSymbol = "arrow.down.circle.fill"
        let expectedLabel = "Pressure falling fast. High migraine risk for the next 24 hours"
        let sut = PressureCornerView(label: label)

        let actualSymbol = try sut.inspect().find(ViewType.Image.self).actualImage().name()
        let actualLabel = try sut.inspect().zStack().accessibilityLabel().string()

        #expect(actualSymbol == expectedSymbol)
        #expect(actualLabel == expectedLabel)
    }

    @Test func theCornerFaceShowsAClockOnceTheReportIsOld() throws {
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.down",
            tone: .notable,
            trend: "Falling",
            change: nil,
            risk: "Low risk",
            riskLevel: .low,
            age: "4 hours ago",
            faceSymbolName: "clock",
            faceCaption: "4h",
            line: "Falling, 4 hours ago",
            accessibilityLabel: "Pressure falling, from 4 hours ago. Low migraine risk for the next 24 hours"
        )
        let expectedSymbol = "clock"
        let expectedLabel = "Pressure falling, from 4 hours ago. Low migraine risk for the next 24 hours"
        let sut = PressureCornerView(label: label)

        let actualSymbol = try sut.inspect().find(ViewType.Image.self).actualImage().name()
        let actualLabel = try sut.inspect().zStack().accessibilityLabel().string()

        #expect(actualSymbol == expectedSymbol)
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
            faceCaption: nil,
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
            trendSymbolName: "arrow.down",
            tone: .notable,
            trend: "Falling",
            change: nil,
            risk: "Low risk",
            riskLevel: .low,
            age: "4 hours ago",
            faceSymbolName: "clock",
            faceCaption: "4h",
            line: "Falling, 4 hours ago",
            accessibilityLabel: "Pressure falling, from 4 hours ago. Low migraine risk for the next 24 hours"
        )
        let expectedTexts = ["Falling", "4 hours ago", "Low risk"]
        let expectedSymbol = "arrow.down"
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
            trendSymbolName: "arrow.down.circle.fill",
            tone: .strong,
            trend: "Falling fast",
            change: "-2.4 hPa in 3 h",
            risk: "High risk",
            riskLevel: .high,
            age: nil,
            faceSymbolName: "arrow.down.circle.fill",
            faceCaption: "High",
            line: "Falling fast · High risk",
            accessibilityLabel: "Pressure falling fast. High migraine risk for the next 24 hours"
        )
        let expectedTexts = ["Falling fast", "-2.4 hPa in 3 h", "High risk"]
        let expectedSymbols = ["arrow.down.circle.fill", "exclamationmark.triangle.fill"]
        let sut = PressureRectangularView(label: label)

        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let actualSymbols = try sut.inspect().findAll(ViewType.Image.self).map { try $0.actualImage().name() }

        #expect(actualTexts == expectedTexts)
        #expect(actualSymbols == expectedSymbols)
    }

    @Test func theCircularFaceShowsTheArrowOverTheRisk() throws {
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.up",
            tone: .calm,
            trend: "Rising",
            change: nil,
            risk: "Moderate risk",
            riskLevel: .moderate,
            age: nil,
            faceSymbolName: "arrow.up",
            faceCaption: "Moderate",
            line: "Rising · Moderate risk",
            accessibilityLabel: "Pressure rising. Moderate migraine risk for the next 24 hours"
        )
        let expectedTexts = ["Moderate"]
        let expectedSymbol = "arrow.up"
        let expectedLabel = "Pressure rising. Moderate migraine risk for the next 24 hours"
        let sut = PressureCircularView(label: label)

        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let actualSymbol = try sut.inspect().find(ViewType.Image.self).actualImage().name()
        let actualLabel = try sut.inspect().zStack().accessibilityLabel().string()

        #expect(actualTexts == expectedTexts)
        #expect(actualSymbol == expectedSymbol)
        #expect(actualLabel == expectedLabel)
    }

    @Test func theInlineFaceShowsOneLine() throws {
        let label = PressureWidgetLabel(
            trendSymbolName: "arrow.right",
            tone: .calm,
            trend: "Steady",
            change: nil,
            risk: "High risk",
            riskLevel: .high,
            age: nil,
            faceSymbolName: "arrow.right",
            faceCaption: "High",
            line: "Steady · High risk",
            accessibilityLabel: "Pressure steady. High migraine risk for the next 24 hours"
        )
        let expectedTexts = ["Steady · High risk"]
        let expectedLabel = "Pressure steady. High migraine risk for the next 24 hours"
        let sut = PressureInlineView(label: label)

        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let actualLabel = try sut.inspect().hStack().accessibilityLabel().string()

        #expect(actualTexts == expectedTexts)
        #expect(actualLabel == expectedLabel)
    }
}
#endif
