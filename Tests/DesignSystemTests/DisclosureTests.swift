import DesignSystem
import Synchronization
import SwiftUI
import Testing
import ViewInspector

@MainActor
@Suite
struct DisclosureTests {
    @Test func aClosedDisclosureHoldsNoContent() throws {
        let sut = Disclosure(isExpanded: .constant(false), identifier: "details") {
            Text("Inside")
        } label: {
            Text("Details")
        }

        let actual = (try? sut.inspect().find(text: "Inside")) == nil

        #expect(actual)
    }

    @Test func anOpenDisclosureHoldsItsContent() throws {
        let expected = "Inside"
        let sut = Disclosure(isExpanded: .constant(true), identifier: "details") {
            Text("Inside")
        } label: {
            Text("Details")
        }

        let actual = try sut.inspect().find(text: expected).string()

        #expect(actual == expected)
    }

    @Test func tappingTheLabelOpensAClosedDisclosure() throws {
        let isExpanded = Mutex(false)
        let binding = Binding { isExpanded.withLock { $0 } } set: { value in isExpanded.withLock { $0 = value } }
        let sut = Disclosure(isExpanded: binding, identifier: "details") {
            Text("Inside")
        } label: {
            Text("Details")
        }

        try sut.inspect().find(viewWithAccessibilityIdentifier: "details").button().tap()

        let actual = isExpanded.withLock { $0 }
        #expect(actual)
    }

    @Test func tappingTheLabelClosesAnOpenDisclosure() throws {
        let isExpanded = Mutex(true)
        let binding = Binding { isExpanded.withLock { $0 } } set: { value in isExpanded.withLock { $0 = value } }
        let sut = Disclosure(isExpanded: binding, identifier: "details") {
            Text("Inside")
        } label: {
            Text("Details")
        }

        try sut.inspect().find(viewWithAccessibilityIdentifier: "details").button().tap()

        let actual = isExpanded.withLock { $0 }
        #expect(!actual)
    }

    @Test(arguments: [(false, "Hidden"), (true, "Shown")])
    func theLabelTellsVoiceOverWhetherTheContentShows(isExpanded: Bool, expected: String) throws {
        let sut = Disclosure(isExpanded: .constant(isExpanded), identifier: "details") {
            Text("Inside")
        } label: {
            Text("Details")
        }

        let actual = try sut.inspect().find(viewWithAccessibilityIdentifier: "details").accessibilityValue().string()

        #expect(actual == expected)
    }

    @Test func theLabelCarriesTheHint() throws {
        let expected = "Shows the day's change."
        let sut = Disclosure(isExpanded: .constant(false), hint: "Shows the day's change.", identifier: "details") {
            Text("Inside")
        } label: {
            Text("Details")
        }

        let actual = try sut.inspect().find(viewWithAccessibilityIdentifier: "details").accessibilityHint().string()

        #expect(actual == expected)
    }

    @Test func theLabelButtonReadsTheLabel() throws {
        let expected = "Details"
        let sut = Disclosure(isExpanded: .constant(false), identifier: "details") {
            Text("Inside")
        } label: {
            Text("Details")
        }

        let actual = try sut.inspect().find(viewWithAccessibilityIdentifier: "details").find(ViewType.Text.self).string()

        #expect(actual == expected)
    }

    @Test func withoutReduceMotionTheContentSlidesInAnAnimation() {
        let expectedAnimation: Animation? = .smooth

        let actual = DisclosureMotion(reduceMotion: false)

        #expect(actual == .slide)
        #expect(actual.animation == expectedAnimation)
    }

    @Test func underReduceMotionTheContentComesAndGoesAtOnce() {
        let expectedAnimation: Animation? = nil

        let actual = DisclosureMotion(reduceMotion: true)

        #expect(actual == .still)
        #expect(actual.animation == expectedAnimation)
    }
}
