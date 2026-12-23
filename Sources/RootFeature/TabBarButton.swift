import DesignSystem
import SwiftUI

// A symbol over a name in the caption size, as iOS's own tab bars draw them, so the bar takes the
// height of one line of controls rather than a row of large buttons. The chosen one differs by more
// than its color: a filled symbol, semibold text, and VoiceOver's "selected".
/// One of the tab bar's four buttons: a screen's symbol above its name, filling its share of the
/// bar, the chosen one in `Color.front`.
struct TabBarButton: View {
    /// The screen the button goes to.
    let screen: Screen
    /// Whether that screen is the one showing.
    let isSelected: Bool
    /// What a tap does.
    let action: () -> Void
    // Here rather than on the bar, so they scale with the text size the bar settles on. At least the
    // 44-point target.
    @ScaledMetric(relativeTo: .caption) private var minimumHeight: CGFloat = 44
    @ScaledSpacing(.withinItem, relativeTo: .caption) private var spacing

    var body: some View {
        Button(action: action) {
            VStack(spacing: spacing) {
                Image(systemName: screen.systemImage)
                    .symbolVariant(isSelected ? .fill : .none)
                    .font(.bodyRegular)
                    .imageScale(.large)
                    .accessibilityHidden(true)
                // The bar picks a text size at which every name fits on one line (TabBar). Laid
                // out at its semibold width whether chosen or not, so the bar settles on the same
                // size whichever screen shows.
                Text(screen.title)
                    .font(.captionRegular.weight(.semibold))
                    .hidden()
                    .overlay {
                        Text(screen.title)
                            .font(isSelected ? .captionRegular.weight(.semibold) : .captionRegular)
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: minimumHeight)
            .foregroundStyle(isSelected ? Color.front : Color.inkMuted)
            .contentShape(Rectangle())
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

    /// The SF Symbol above the name, filled when its screen shows: a gauge for the pressure now, a
    /// line chart for the history.
    fileprivate var systemImage: String {
        switch self {
        case .home: "gauge.with.dots.needle.67percent"
        case .history: "chart.xyaxis.line"
        case .insights: "lightbulb"
        case .settings: "gearshape"
        }
    }
}
