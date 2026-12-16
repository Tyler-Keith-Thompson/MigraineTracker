import SwiftUI
import Testing
import ViewInspector
@testable import HistoryFeature

// The screen holds no state and resolves nothing, so it is inspected as built, with no container
// and no host.
@MainActor
@Suite
struct HistoryViewTests {
    @Test func theScreenIsTitledHistoryAsAHeader() throws {
        let sut = HistoryView()

        let actual = try sut.inspect().find(text: "History").accessibilityTraits()

        #expect(actual.contains(.isHeader))
    }

    @Test func theScreenSaysThePressureAndMigraineHistoryWillShowThere() throws {
        let expected = "Your pressure history and your migraines will show here, so you can see how the pressure changed before each one."
        let sut = HistoryView()

        let actual = try sut.inspect().find(text: expected).string()

        #expect(actual == expected)
    }

    @Test func theIconOnlyDecorates() throws {
        let sut = HistoryView()

        let actual = try sut.inspect().find(ViewType.Image.self).accessibilityHidden()

        #expect(actual)
    }
}
