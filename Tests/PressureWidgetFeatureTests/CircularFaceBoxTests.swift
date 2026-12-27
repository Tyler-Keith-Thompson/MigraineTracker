import Foundation
import Testing
@testable import PressureWidgetFeature

// The boxes are what keeps the circular face's words whole: each text is drawn inside its box, so none
// is cut off by the circle the watch shows as long as every box is in it.
@Suite
struct CircularFaceBoxTests {
    @Test(arguments: [CircularFaceBox.symbol, .words, .age, .alone])
    func everyBoxOfTheFaceLiesWholeInItsCircle(box: CircularFaceBox) {
        let radius = 0.5
        let cornerAcross = box.width / 2
        let topEdge = abs(box.top - radius)
        let bottomEdge = abs(box.top + box.height - radius)

        #expect(hypot(cornerAcross, topEdge) <= radius)
        #expect(hypot(cornerAcross, bottomEdge) <= radius)
    }

    @Test(arguments: [CircularFaceBox.words, .age])
    func theCaptionsBoxStartsNoHigherThanTheSymbolsEnds(caption: CircularFaceBox) {
        let symbol = CircularFaceBox.symbol
        let expectedHighest = symbol.top + symbol.height

        #expect(caption.top >= expectedHighest)
    }
}
