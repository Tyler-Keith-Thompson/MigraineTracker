import DesignSystem
import SwiftUI

/// The four large buttons that pick how far back the pressure charts reach: Day, Week, Month and
/// All.
///
/// The chosen one differs by more than its color: bold text, a fill behind it, and VoiceOver's
/// "selected". The buttons sit in one row at the standard text sizes, two rows of two at the larger
/// ones, and one column at the accessibility sizes, so every name fits on its button.
struct HistoryPeriodPicker: View {
    /// The period the charts show.
    @Binding var selection: HistoryPeriod
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 8
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columnCount), spacing: spacing) {
            ForEach(HistoryPeriod.allCases, id: \.self) { period in
                button(period)
            }
        }
    }

    // Four names in a row fit the narrowest iPhone up to the large size, the default; two do up to
    // the largest standard size.
    /// How many buttons go in a row at the person's text size.
    private var columnCount: Int {
        if dynamicTypeSize.isAccessibilitySize {
            1
        } else if dynamicTypeSize <= .large {
            4
        } else {
            2
        }
    }

    private func button(_ period: HistoryPeriod) -> some View {
        let isSelected = period == selection
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button {
            selection = period
        } label: {
            Text(period.title)
                .font(isSelected ? .title2Bold : .title2Regular)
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
        .accessibilityLabel(period.title)
        .accessibilityHint("Charts the pressure, \(period.span)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("historyPeriod")
    }
}
