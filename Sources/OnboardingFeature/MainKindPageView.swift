import DesignSystem
import MigraineLog
import SwiftUI

// Settings' main kind page holds the same choices in a module the onboarding can't import (a feature
// module depends on none of the others): these few lines are repeated rather than shared. Other,
// which asks for a name in a text field, stays in Settings, which the page names.
/// The onboarding's page that asks which kind of pain the one-tap button logs: a large choice for
/// each kind, two to a row, one at the accessibility sizes, the one picked now marked, and "Not
/// now", which keeps it. A tap on a choice picks it and goes on.
///
/// It keeps no state: each button calls the closure it was given, so the onboarding decides what
/// each one does.
struct MainKindPageView: View {
    /// The kind picked now, marked among the choices.
    let kind: PainKind
    let onPick: (PainKind) -> Void
    let onNotNow: () -> Void
    let onSkip: () -> Void
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        PageLayout(symbol: MainKindPageCopy.symbol, title: MainKindPageCopy.title, paragraphs: MainKindPageCopy.paragraphs) {
            ChoiceRows(MainKindChoice.allCases, columns: dynamicTypeSize.isAccessibilitySize ? 1 : 2, spacing: rowSpacing) { choice in
                let isSelected = choice.holds(kind)
                Button {
                    onPick(choice.kind(keeping: kind))
                } label: {
                    Text(choice.title)
                }
                .buttonStyle(.choice(isSelected: isSelected))
                .accessibilityLabel(choice.title)
                .accessibilityHint(MainKindPageCopy.pickHint(choice.title))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        } actions: {
            PageButton(title: OnboardingCopy.notNow, hint: MainKindPageCopy.notNowHint, style: .text, action: onNotNow)
        } more: {
            PageButton(title: OnboardingCopy.skip, hint: OnboardingCopy.skipHint, style: .text, action: onSkip)
        }
    }
}

/// A choice of the main kind page: one for each kind the app names.
enum MainKindChoice: CaseIterable {
    case migraine
    case headache
    case jointPain
    case backPain

    /// What the choice says.
    var title: String {
        switch self {
        case .migraine: "Migraine"
        case .headache: "Headache"
        case .jointPain: "Joint pain"
        case .backPain: "Back pain"
        }
    }

    /// Whether `kind` is this choice's.
    func holds(_ kind: PainKind) -> Bool {
        switch (self, kind) {
        case (.migraine, .migraine), (.headache, .headache), (.jointPain, .jointPain), (.backPain, .backPain): true
        default: false
        }
    }

    // Joint pain where the person said, kept when its choice is tapped again, as Settings keeps it.
    /// The kind a tap on the choice picks, given the one picked now.
    func kind(keeping current: PainKind) -> PainKind {
        switch self {
        case .migraine: .migraine
        case .headache: .headache
        case .jointPain: if case .jointPain = current { current } else { .jointPain(nil) }
        case .backPain: .backPain
        }
    }
}
