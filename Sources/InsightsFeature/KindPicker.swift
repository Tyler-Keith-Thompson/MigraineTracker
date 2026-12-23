import DesignSystem
import InsightsModule
import MigraineLog
import SwiftUI

// History's chips, written again without its chart symbols, which belong to History's marks: a
// screen module depending on another for one control would tie the two screens together.
/// The chips that pick which kinds of pain the insights show: "All kinds", then one for each kind
/// logged, in one row that scrolls sideways; nothing while the log holds fewer than two kinds.
///
/// The chosen one differs by more than its color: a fill and a thicker outline, and VoiceOver's
/// "selected".
struct KindPicker: View {
    /// The categories the log holds, in the order to offer them.
    let categories: [PainKind.Category]
    /// The person's pick.
    @Binding var filter: PainKindFilter

    var body: some View {
        let choices = PainKindFilter.choices(among: categories)
        // Nothing at all, rather than an empty row, so the screen keeps no gap for it.
        if !choices.isEmpty {
            ChipRow {
                ForEach(choices, id: \.self) { choice in
                    button(choice)
                }
            }
        }
    }

    private func button(_ choice: PainKindFilter) -> some View {
        let isSelected = choice == filter.resolved(among: categories)
        return Button(choice.title) {
            filter = choice
        }
        .buttonStyle(.chip(isSelected: isSelected))
        .accessibilityLabel(choice.title)
        .accessibilityHint(choice.hint)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension PainKindFilter {
    /// The choice's name, as its button writes it: "All kinds", or the kind's title.
    fileprivate var title: String {
        switch self {
        case .all: InsightsCopy.allKinds
        case .only(let category): category.kind.title
        }
    }

    /// What picking the choice does, as VoiceOver says after its name.
    fileprivate var hint: String {
        switch self {
        case .all: InsightsCopy.allKindsHint
        case .only(let category): InsightsCopy.onlyHint(category.kind)
        }
    }
}
