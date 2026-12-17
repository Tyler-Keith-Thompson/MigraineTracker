#if os(iOS) || os(watchOS)
import SwiftUI
import WidgetKit

/// The rectangular face, which the Smart Stack shows too: the trend with its arrow in the largest
/// type, the risk under it, and the report's age once it is old.
struct PressureRectangularView: View {
    /// What the face shows.
    let label: PressureWidgetLabel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if let symbolName = label.trendSymbolName {
                    Image(systemName: symbolName)
                        .widgetAccentable()
                        .accessibilityHidden(true)
                }
                Text(label.trend)
            }
            .font(.widgetTrend)
            if let risk = label.risk {
                Text(risk)
                    .font(.widgetWords)
            }
            if let age = label.age {
                Text(age)
                    .font(.widgetWords)
                    .foregroundStyle(.secondary)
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
