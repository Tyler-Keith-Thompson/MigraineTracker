import DesignSystem
import SwiftUI
import Testing
import ViewInspector

@MainActor
@Suite
struct SavedNoteTests {
    @Test func aNoteSaysItsWords() throws {
        let expected = "Saved: poor sleep, stress"

        let sut = SavedNote(expected)

        let actual = try sut.inspect().find(ViewType.Text.self).string()
        #expect(actual == expected)
    }

    @Test func theCheckMarkIsHiddenFromVoiceOver() throws {
        let sut = SavedNote("Hunch saved")

        let actual = try sut.inspect().find(ViewType.Image.self).accessibilityHidden()

        #expect(actual)
    }
}
