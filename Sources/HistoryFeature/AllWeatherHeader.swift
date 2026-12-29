import DesignSystem
import SwiftUI

// Not a ChartHeader, whose lines for a value and a time would push the key down an iPhone's screen: here
// the key holds the values.
/// The heading over the chart of all the weather: its title with when the values in the key are from
/// beside it, or under it at the accessibility text sizes; and, while the chart draws sleep or heart rate
/// variability, the button that explains them after the title, or at the accessibility sizes under the time.
struct AllWeatherHeader: View {
    /// "Latest: Dec 15, 3:00 – 4:00 PM", or the moment selected's span; nil while there is nothing to show.
    let time: String?
    /// The button that explains the Health data, or nil while the chart draws none.
    var legendButton: HealthLegendButton?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.betweenItems) private var spacing
    // The symbol's room beside the title; the button reaches past it, to its 44 points.
    @ScaledMetric(relativeTo: .body) private var symbolRoom: CGFloat = 28

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        // From the sizes where the title, the symbol and the time no longer fit an iPhone SE's line.
        let isStacked = isLarge || (legendButton != nil && dynamicTypeSize >= .xxLarge)
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: spacing))
        layout {
            title(isLarge: isLarge)
                // The button reaches over the time and the caption, which would otherwise take its taps.
                .zIndex(1)
            if let time {
                Text(time)
                    .font(.footnoteRegular.monospacedDigit())
                    .foregroundStyle(Color.inkMuted)
                    // One line beside the title, shrinking for the widest hours, so the plot under the
                    // finger never moves.
                    .lineLimit(isLarge ? nil : 1)
                    .minimumScaleFactor(isLarge ? 1 : 0.75)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .trailing)
                    .accessibilityIdentifier("allWeatherTime")
            }
            if isLarge {
                legendButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Laid over the title's line rather than in it, whose height the 44 points would double, pushing the
    // key down an iPhone's screen.
    @ViewBuilder private func title(isLarge: Bool) -> some View {
        let text = Text("All weather")
            .font(.bodyEmphasized)
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: !isLarge, vertical: true)
            .accessibilityAddTraits(.isHeader)
        if let legendButton, !isLarge {
            text
                .padding(.trailing, symbolRoom)
                .overlay(alignment: .trailing) {
                    legendButton
                        .fixedSize()
                        .frame(width: symbolRoom)
                }
        } else {
            text
        }
    }
}
