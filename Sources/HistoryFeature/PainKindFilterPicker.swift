import AllWeatherChart
import DesignSystem
import MigraineLog
import SwiftUI

/// The chips that pick which kinds of pain the history shows: "All kinds", then one for each kind
/// logged ("Migraine", "Joint pain", "Sinus pain"), each with its kind's symbol, in one row that
/// scrolls sideways; nothing while the log holds fewer than two kinds.
///
/// Picking a kind shows only its marks on the charts, its entries in the callout and its rows in
/// the log. The chosen one differs by more than its color: a fill behind it, and VoiceOver's
/// "selected".
struct PainKindFilterPicker: View {
    /// The categories the log held when it was last read, in the order to offer them; with fewer
    /// than two there are no chips.
    let categories: [PainKind.Category]
    /// The person's pick, which the screen shows by while the log still holds its kind and another
    /// (``PainKindFilter/resolved(among:)``).
    @Binding var filter: PainKindFilter
    @ScaledSpacing(.withinItem) private var symbolSpacing

    var body: some View {
        let choices = PainKindFilter.choices(among: categories)
        // Nothing at all, rather than an empty row, so the screen keeps no gap for it.
        if !choices.isEmpty {
            ChipRow {
                ForEach(choices, id: \.self) { choice in
                    chip(choice)
                }
            }
        }
    }

    private func chip(_ choice: PainKindFilter) -> some View {
        let isSelected = choice == filter.resolved(among: categories)
        return Button {
            filter = choice
        } label: {
            HStack(spacing: symbolSpacing) {
                if case .only(let category) = choice {
                    PainMarkSymbol(style: PainMarkStyle(category))
                }
                Text(choice.title)
            }
        }
        .buttonStyle(.chip(isSelected: isSelected))
        .accessibilityLabel(choice.title)
        .accessibilityHint(choice.hint)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("painKindFilter")
    }
}

extension PainKindFilter {
    /// The choice's name, as its chip writes it: "All kinds", or the kind's title.
    fileprivate var title: String {
        switch self {
        case .all: "All kinds"
        case .only(let category): category.kind.title
        }
    }

    /// What picking the choice does, as VoiceOver says after its name.
    fileprivate var hint: String {
        switch self {
        case .all: "Shows every kind on the charts and in your log"
        case .only(let category): "Shows only \(category.kind.plural) on the charts and in your log"
        }
    }
}
