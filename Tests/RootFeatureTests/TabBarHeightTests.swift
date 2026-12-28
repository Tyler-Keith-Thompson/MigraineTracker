import SwiftUI
import Testing
import UIKit
@testable import RootFeature

// Each of the bar's buttons is offered a quarter of an iPhone SE's width and no height at all, less than
// any layout would leave it, so what is measured is the least it can be.
@MainActor
@Suite(.serialized)
struct TabBarHeightTests {
    @Test(
        "No button of the tab bar gets less than 44 points of height, whatever the text size",
        arguments: Screen.allCases,
        [DynamicTypeSize.xSmall, .small, .medium, .large, .xxxLarge]
    )
    func noButtonGetsLessThan44Points(screen: Screen, textSize: DynamicTypeSize) {
        let sut = UIHostingController(rootView: TabBarButton(screen: screen, isSelected: false) {}.dynamicTypeSize(textSize))

        let actual = sut.sizeThatFits(in: CGSize(width: 93, height: 0))

        #expect(actual.height >= 44)
    }
}
