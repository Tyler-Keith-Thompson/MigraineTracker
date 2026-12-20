import DesignSystem
import MigraineLog
import SwiftUI

/// The large buttons that pick which kinds of pain the history shows: "All kinds", then one for
/// each kind logged ("Migraine", "Joint pain", "Sinus pain"), each with its kind's symbol; nothing
/// while the log holds fewer than two kinds.
///
/// Picking a kind shows only its marks on the charts, its entries in the readout and its rows in
/// the list. The chosen one differs by more than its color: bold text, a fill behind it, and
/// VoiceOver's "selected". The buttons sit two to a row at the standard text sizes and in one
/// column at the accessibility sizes, so a kind's name wraps between words rather than inside one.
struct PainKindFilterPicker: View {
    /// The categories the log held when it was last read, in the order to offer them; with fewer
    /// than two there are no buttons.
    let categories: [PainKind.Category]
    /// The person's pick, which the screen shows by while the log still holds its kind and another
    /// (``PainKindFilter/resolved(among:)``).
    @Binding var filter: PainKindFilter
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 8
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56
    private let padding: CGFloat = 8

    var body: some View {
        // Two to a row rather than the periods' four: a kind's name is longer than a period's.
        let columnCount = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        let choices = PainKindFilter.choices(among: categories)
        // Nothing at all, rather than an empty grid, so the screen keeps no gap for it.
        if !choices.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columnCount), spacing: spacing) {
                ForEach(choices, id: \.self) { choice in
                    button(choice)
                }
            }
        }
    }

    private func button(_ choice: PainKindFilter) -> some View {
        let isSelected = choice == filter.resolved(among: categories)
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button {
            filter = choice
        } label: {
            HStack(spacing: spacing) {
                if case .only(let category) = choice {
                    PainMarkSymbol(style: PainMarkStyle(category))
                }
                Text(choice.title)
                    .font(isSelected ? .title2Bold : .title2Regular)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(padding)
            .frame(maxWidth: .infinity, minHeight: buttonHeight)
            .foregroundStyle(isSelected ? Color.selectedContent : Color.textSecondary)
            .background {
                if isSelected {
                    shape.fill(Color.selectedFill)
                }
            }
            .overlay {
                shape.strokeBorder(isSelected ? Color.selectedContent : Color.textSecondary, lineWidth: 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityHint(choice.hint)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("painKindFilter")
    }
}

extension PainKindFilter {
    /// The choice's name, as its button writes it: "All kinds", or the kind's title.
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
