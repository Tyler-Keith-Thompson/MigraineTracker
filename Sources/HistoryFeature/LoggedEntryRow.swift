import DesignSystem
import SwiftUI

/// One row of the history's list: what it holds, stacked, inside a thin outline.
struct LoggedEntryRow<Content: View>: View {
    @ViewBuilder let content: Content
    // The gaps grow with the text; the padding stays fixed, since padding that grew would squeeze
    // the largest text sizes into a narrow column.
    private let padding: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color.textSecondary, lineWidth: 1)
        }
    }
}
