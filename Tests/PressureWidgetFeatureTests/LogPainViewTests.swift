// The log widget's face as ViewInspector reads it, in the watch simulator; LogPainSnapshotTests, in
// PressureWidgetFeatureSnapshotTests, pins how it looks. What a tap does is LogMainPainIntentTests'.
#if os(watchOS)
import Foundation
import MigraineLog
import SwiftUI
import Testing
import ViewInspector
@testable import PressureWidgetFeature

@MainActor
@Suite
struct LogPainViewTests {
    @Test func theButtonNamesTheMainKindInItsWordsAndToVoiceOver() throws {
        let expected = "Log joint pain in the knees"
        let sut = LogPainView(face: .button(.jointPain(.knees), wasUnsaved: false))

        let button = try sut.inspect().find(ViewType.Button.self)
        let actualWords = try button.labelView().find(ViewType.Text.self).string()
        let actualLabel = try button.accessibilityLabel().string()

        #expect(actualWords == expected)
        #expect(actualLabel == expected)
    }

    @Test func aTryThatWasntSavedSaysSoOverTheButton() throws {
        let sut = LogPainView(face: .button(.headache, wasUnsaved: true))

        let actual = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        let buttons = try sut.inspect().findAll(ViewType.Button.self)

        #expect(actual.first == "Wasn't saved. Try again.")
        #expect(buttons.count == 1)
    }

    @Test func anEntryLoggedStandsInTheButtonsPlace() throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_435_840), kind: .headache)
        let sut = LogPainView(face: .logged(entry))

        let actual = try sut.inspect().find(where: { (try? $0.accessibilityLabel().string())?.hasPrefix("Headache logged at ") == true })
        let buttons = try sut.inspect().findAll(ViewType.Button.self)

        #expect(try actual.accessibilityLabel().string().hasPrefix("Headache logged at "))
        #expect(buttons.isEmpty)
    }
}
#endif
