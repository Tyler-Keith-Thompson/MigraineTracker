import DesignSystem
import SwiftUI

/// One of the tab bar's four buttons: a screen's icon above its name, filling its share of the
/// bar.
///
/// The chosen one differs by more than its color: bold text, a fill behind it, and VoiceOver's
/// "selected".
struct TabBarButton: View {
    /// The screen the button goes to.
    let screen: Screen
    /// Whether that screen is the one showing.
    let isSelected: Bool
    /// What a tap does.
    let action: () -> Void
    // Here rather than on the bar, so they scale with the text size the bar settles on.
    @ScaledMetric(relativeTo: .title2) private var minimumHeight: CGFloat = 64
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 4
    @ScaledMetric(relativeTo: .title2) private var padding: CGFloat = 8
    @ScaledMetric(relativeTo: .title2) private var sidePadding: CGFloat = 2
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        Button(action: action) {
            VStack(spacing: spacing) {
                Image(systemName: screen.systemImage)
                    .font(.title2Bold)
                    .accessibilityHidden(true)
                // The bar picks a text size at which every name fits on one line (TabBar). Laid
                // out at its bold width whether chosen or not, so the bar settles on the same size
                // whichever screen shows.
                Text(screen.title)
                    .font(.title2Bold)
                    .hidden()
                    .overlay {
                        Text(screen.title)
                            .font(isSelected ? .title2Bold : .title2Regular)
                    }
            }
            // Little at the sides, so a name has most of its quarter of a narrow phone.
            .padding(.vertical, padding)
            .padding(.horizontal, sidePadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: minimumHeight)
            .foregroundStyle(isSelected ? Color.selectedContent : Color.textSecondary)
            .background {
                if isSelected {
                    shape.fill(Color.selectedFill)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(screen.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        // Where the bar holds the text below the person's size, a long press shows the name at it.
        .accessibilityShowsLargeContentViewer()
    }
}

extension Screen {
    /// The screen's name, as its button writes it and VoiceOver says it.
    fileprivate var title: String {
        switch self {
        case .home: "Home"
        case .history: "History"
        case .insights: "Insights"
        case .settings: "Settings"
        }
    }

    /// The SF Symbol above the name.
    fileprivate var systemImage: String {
        switch self {
        case .home: "house.fill"
        case .history: "chart.bar.fill"
        case .insights: "lightbulb.fill"
        case .settings: "gearshape.fill"
        }
    }
}
