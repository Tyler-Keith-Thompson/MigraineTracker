import DesignSystem
import MigraineLog
import SwiftUI
import Testing
import UIKit
@testable import HomeFeature

// A short screen closes up its gaps and the curve, never a button. Each of the home screen's buttons is
// measured in an iPhone SE's 335 points between the margins and offered no height at all, less than any
// layout would leave it. What the whole screen looks like is pinned by HomeViewFitSnapshotTests.
@MainActor
@Suite(.serialized)
struct HomeViewShortScreenTests {
    enum HomeButton: CaseIterable {
        case mainKind
        case confirming
        case otherKind
        case undo
        case notifyMe
        case dismissOffer
        case details

        @MainActor @ViewBuilder var view: some View {
            switch self {
            case .mainKind:
                MainKindButton(mainKind: .migraine, confirmation: nil, isBusy: false) {}
            case .confirming:
                MainKindButton(
                    mainKind: .migraine,
                    confirmation: MainKindButton.Confirmation(words: "Logged at 3:44 PM", accessibilityLabel: "Migraine logged at 3:44 PM"),
                    isBusy: false
                ) {}
            case .otherKind:
                OtherKindButton(isOnOneLine: false, isBusy: false) {}
            case .undo:
                UndoButton(kind: .migraine) {}
            // As MigraineRiskView draws them, whose buttons are its own.
            case .notifyMe:
                Button("Notify me") {}.buttonStyle(.compact)
            case .dismissOffer:
                Button {} label: { Image(systemName: "xmark") }.buttonStyle(.icon)
            case .details:
                Disclosure(isExpanded: .constant(false), identifier: "homeDetails") {
                    EmptyView()
                } label: {
                    Text("Details")
                }
            }
        }
    }

    @Test("No button gets less than 44 points of height", arguments: HomeButton.allCases, [DynamicTypeSize.large, .xxxLarge])
    func noButtonGetsLessThan44Points(button: HomeButton, textSize: DynamicTypeSize) {
        let sut = UIHostingController(rootView: button.view.dynamicTypeSize(textSize))

        let actual = sut.sizeThatFits(in: CGSize(width: 335, height: 0))

        #expect(actual.height >= 44)
    }
}
