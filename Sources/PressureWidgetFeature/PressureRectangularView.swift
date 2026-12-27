#if os(iOS) || os(watchOS)
import MigrainePrediction
import SwiftUI
import WidgetKit

// The report carries no series to draw the day's curve from (PressureWidgetLabel), so the face leads
// with the trend's arrow, in its color, and the change it stands for.
/// The rectangular face, which the Smart Stack shows too: the trend's arrow and words in the largest
/// type, the change over three hours under it (or the report's age once it is old), and the risk with
/// its symbol.
struct PressureRectangularView: View {
    /// What the face shows.
    let label: PressureWidgetLabel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: WidgetSpacing.withinItem) {
                if let symbolName = label.trendSymbolName {
                    Image(systemName: symbolName)
                        .foregroundStyle(label.tone.color)
                        .widgetAccentable()
                        .accessibilityHidden(true)
                }
                Text(label.trend)
            }
            .font(.widgetTrend)
            if let second = label.age ?? label.change {
                Text(second)
                    .font(.widgetWords.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let risk = label.risk, let level = label.riskLevel {
                HStack(spacing: WidgetSpacing.withinItem) {
                    Image(systemName: level.symbolName)
                        .foregroundStyle(level.tone.color)
                        .widgetAccentable()
                        .accessibilityHidden(true)
                    Text(risk)
                }
                .font(.widgetWords)
            }
        }
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        // A face has a fixed size, so its text grows only as far as the face holds it; VoiceOver
        // reads all of it at any size.
        .dynamicTypeSize(...DynamicTypeSize.largestFace)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.accessibilityLabel)
    }
}
#endif
