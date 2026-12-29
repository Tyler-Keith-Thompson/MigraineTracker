import SwiftUI
import Testing
import UIKit
@testable import AllWeatherChart
@testable import HistoryFeature

// The key is offered no height at all, less than any layout would leave it, so what is measured is the
// least an entry can be, in an iPhone SE's 335 points between the margins. One entry is one row.
@MainActor
@Suite(.serialized)
struct SeriesKeyHeightTests {
    @Test(
        "An entry of the key to all the weather gets no less than 44 points of height, whatever the text size",
        arguments: [DynamicTypeSize.xSmall, .small, .medium, .large, .xxxLarge]
    )
    func anEntryGetsNoLessThan44Points(textSize: DynamicTypeSize) {
        let entry = SeriesKey.Entry(
            series: .weather(.temperature), value: "52°F", time: nil, spoken: "Latest 52 degrees Fahrenheit.", isDrawn: true
        )
        let expectedLeast: CGFloat = 44
        let sut = UIHostingController(rootView: SeriesKey(entries: [entry], forward: .constant(nil)).dynamicTypeSize(textSize))

        let actual = sut.sizeThatFits(in: CGSize(width: 335, height: 0))

        #expect(actual.height >= expectedLeast)
    }
}
