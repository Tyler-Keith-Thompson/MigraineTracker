#if os(iOS) || os(watchOS)
import SwiftUI
import WidgetKit

/// The inline face, one line of text: the trend with its arrow, and the risk, or the report's age
/// once it is old.
struct PressureInlineView: View {
    /// What the face shows.
    let label: PressureWidgetLabel

    var body: some View {
        HStack(spacing: WidgetSpacing.withinItem) {
            if let symbolName = label.trendSymbolName {
                Image(systemName: symbolName)
                    .accessibilityHidden(true)
            }
            Text(label.line)
                .minimumScaleFactor(0.5)
        }
        // A face has a fixed size, so its text grows only as far as the face holds it; VoiceOver
        // reads all of it at any size.
        .dynamicTypeSize(...DynamicTypeSize.largestFace)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.accessibilityLabel)
    }
}
#endif
