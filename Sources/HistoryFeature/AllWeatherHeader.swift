import DesignSystem
import SwiftUI

// Not a ChartHeader, whose lines for a value and a time would push the key down an iPhone's screen: here
// the key holds the values.
/// The heading over the chart of all the weather: its title with when the values in the key are from
/// beside it, or under it at the accessibility text sizes.
struct AllWeatherHeader: View {
    /// "Latest: Dec 15, 3:00 – 4:00 PM", or the moment selected's span; nil while there is nothing to show.
    let time: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.betweenItems) private var spacing

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: spacing))
        layout {
            Text("All weather")
                .font(.bodyEmphasized)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: !isLarge, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let time {
                Text(time)
                    .font(.footnoteRegular.monospacedDigit())
                    .foregroundStyle(Color.inkMuted)
                    // One line beside the title, shrinking for the widest hours, so the plot under the
                    // finger never moves.
                    .lineLimit(isLarge ? nil : 1)
                    .minimumScaleFactor(isLarge ? 1 : 0.75)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: isLarge ? .leading : .trailing)
                    .accessibilityIdentifier("allWeatherTime")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
