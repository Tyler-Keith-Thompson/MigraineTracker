import DesignSystem
import InsightsModule
import MigraineLog
import SwiftUI

// History's picker, written again without its chart symbols, which belong to History's marks: a
// screen module depending on another for one control would tie the two screens together.
/// The large buttons that pick which kinds of pain the insights show: "All kinds", then one for
/// each kind logged; nothing while the log holds fewer than two kinds.
///
/// The chosen one differs by more than its color: bold text, a fill behind it, and VoiceOver's
/// "selected". Two to a row at the standard text sizes, one at the accessibility sizes.
struct KindPicker: View {
    /// The categories the log holds, in the order to offer them.
    let categories: [PainKind.Category]
    /// The person's pick.
    @Binding var filter: PainKindFilter
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 8
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56
    private let padding: CGFloat = 8

    var body: some View {
        let columnCount = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        let choices = PainKindFilter.choices(among: categories)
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
            Text(choice.title)
                .font(isSelected ? .title2Bold : .title2Regular)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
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
