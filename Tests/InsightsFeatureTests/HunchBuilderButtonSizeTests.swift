import Announcements
import DependencyInjection
import Foundation
import Hunches
import MigraineLog
import SwiftUI
import Testing
import TrainingSetModule
import UIKit
import ViewInspector
@testable import InsightsFeature

// SwiftUI gives a test no frame of a button inside a view, so each button the builder holds is drawn by itself,
// with its own words and style. It is offered no height, and 100 points of width, less than half a row of
// choices on a 320-point iPhone, so what is measured is the least it can be there.
@MainActor
@Suite(.serialized)
struct HunchBuilderButtonSizeTests {
    @Test(
        "No button of the builder gets less than 44 points each way, whatever the text size",
        arguments: [DynamicTypeSize.xSmall, .large, .xxxLarge, .accessibility3, .accessibility5]
    )
    func noButtonGetsLessThan44PointsEitherWay(textSize: DynamicTypeSize) throws {
        try withTestContainer {
            Container.announcementService.useProduction()
            let units = InsightUnits(
                pressureUnit: .inchesOfMercury,
                temperatureUnit: .fahrenheit,
                locale: Locale(identifier: "en_US"),
                calendar: TrainingSet.gregorianInGMT
            )
            // Two conditions, so each can be removed and another added.
            let hunch = try Hunch(kinds: .all, conditions: [
                HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002),
                HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11)
            ])
            // For each condition five series, five measures, two directions, − and +, and Remove; then the
            // button that adds a condition, Save and Cancel.
            let expectedCount = 2 * 15 + 3
            @MainActor func leastSize(_ words: String, _ style: some ButtonStyle) -> CGSize {
                UIHostingController(rootView: Button(words) {}.buttonStyle(style).dynamicTypeSize(textSize))
                    .sizeThatFits(in: CGSize(width: 100, height: 0))
            }

            let sut = HunchBuilder(
                editing: .constant(.editing(HunchDraft(editing: hunch, units: units), problem: nil)),
                units: units,
                announcements: Container.announcementService()
            )
            let buttons = try sut.inspect().findAll(ViewType.Button.self)
            let actual = try buttons.map { button in
                let words = try button.labelView().text().string()
                guard let style = try? button.buttonStyle() as? any ButtonStyle else {
                    // Remove, which has no style, is held to a least size by its own frame.
                    let frame = try button.flexFrame()
                    return (words: words, size: CGSize(width: frame.minWidth, height: frame.minHeight))
                }
                return (words: words, size: leastSize(words, style))
            }

            #expect(actual.count == expectedCount)
            #expect(actual.map(\.words).contains("−"))
            #expect(actual.map(\.words).contains("+"))
            let tooSmall = actual.filter { $0.size.width < 44 || $0.size.height < 44 }
            #expect(tooSmall.isEmpty, "\(tooSmall)")
        }
    }
}
