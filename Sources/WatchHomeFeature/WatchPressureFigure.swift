import SwiftUI

/// The top of the watch's screen: the pressure in large type beside its trend's arrow, over the trend
/// in words and its change.
struct WatchPressureFigure: View {
    let label: WatchPressureLabel
    /// The arrow's color.
    let trendColor: Color

    // The arrow beside the figure in the trend's color, its shape saying the direction, so the color
    // is never alone; the words under it say what the arrow is of, over the change.
    var body: some View {
        VStack(spacing: WatchSpacing.withinItem) {
            HStack(alignment: .firstTextBaseline, spacing: WatchSpacing.withinItem) {
                if let symbolName = label.trend?.symbolName {
                    Image(systemName: symbolName)
                        .font(.watchAction)
                        .foregroundStyle(trendColor)
                        .accessibilityHidden(true)
                }
                Text(label.figure)
                    .font(.watchFigure)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let unit = label.unit {
                    Text(unit)
                        .font(.watchNote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label.accessibilityLabel)
            .accessibilityIdentifier("pressure")
            if let trend = label.trend {
                VStack(spacing: 0) {
                    Text(trend.title)
                        .fixedSize(horizontal: false, vertical: true)
                    if let change = trend.change {
                        Text(change)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.watchNote)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(trend.accessibilityLabel)
                .accessibilityIdentifier("pressureTendency")
            }
        }
    }
}
