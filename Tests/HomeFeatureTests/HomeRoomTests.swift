import SwiftUI
import Testing
@testable import HomeFeature

@Suite
struct HomeRoomTests {
    @Test("A room under 480 points high is short, and one of 480 or more isn't", arguments: [
        (CGFloat(0), true), (479.5, true), (480, false), (900, false)
    ])
    func aRoomUnder480PointsIsShort(height: CGFloat, expected: Bool) {
        let actual = HomeRoom(height: height, textSize: .large)

        #expect(actual.isShort == expected)
        #expect(actual.height == height)
    }

    @Test("A short room closes up at every standard text size and at no accessibility one", arguments: DynamicTypeSize.allCases)
    func aShortRoomClosesUpAtTheStandardTextSizesAlone(textSize: DynamicTypeSize) {
        let actual = HomeRoom(height: 400, textSize: textSize)

        #expect(actual.isShort == !textSize.isAccessibilitySize)
    }
}
