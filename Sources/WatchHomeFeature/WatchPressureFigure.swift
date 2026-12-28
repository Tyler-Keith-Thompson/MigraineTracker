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
            // The unit goes under the digits where it doesn't fit beside them, which costs a short line;
            // digits shrunk to make room would come out smaller at the largest text size than at the one
            // before it.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: WatchSpacing.withinItem) {
                    arrow
                    digits
                    unit
                }
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: WatchSpacing.withinItem) {
                        arrow
                        digits
                    }
                    unit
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

    @ViewBuilder private var arrow: some View {
        if let symbolName = label.trend?.symbolName {
            Image(systemName: symbolName)
                .font(.watchAction)
                .foregroundStyle(trendColor)
                .accessibilityHidden(true)
        }
    }

    // One line always, whole: a number broken in two, or cut short, reads as another number.
    private var digits: some View {
        Text(label.figure)
            .font(.watchFigure)
            .foregroundStyle(.primary)
            .fixedSize()
    }

    @ViewBuilder private var unit: some View {
        if let unit = label.unit {
            Text(unit)
                .font(.watchNote)
                .foregroundStyle(.secondary)
        }
    }
}
