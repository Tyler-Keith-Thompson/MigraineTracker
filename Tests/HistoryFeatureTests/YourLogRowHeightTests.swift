import SwiftUI
import Testing
import UIKit
@testable import AllWeatherChart
@testable import HistoryFeature

// The row is offered no height at all, less than any layout would leave it, so what is measured is the
// least it can be, in an iPhone SE's 335 points between the margins. The hairline over it adds a point at
// most, which the row doesn't answer to.
@MainActor
@Suite(.serialized)
struct YourLogRowHeightTests {
    @Test(
        "The row that opens the log gets no less than 44 points of height, whatever the text size",
        arguments: [DynamicTypeSize.xSmall, .small, .medium, .large, .xxxLarge]
    )
    func theRowGetsNoLessThan44Points(textSize: DynamicTypeSize) {
        let sut = UIHostingController(rootView: YourLogRow(count: 3, deletionFailure: nil) {}.dynamicTypeSize(textSize))

        let actual = sut.sizeThatFits(in: CGSize(width: 335, height: 0))

        #expect(actual.height >= 45)
    }
}
