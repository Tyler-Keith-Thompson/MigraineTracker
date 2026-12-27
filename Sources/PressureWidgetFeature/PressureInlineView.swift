#if os(iOS) || os(watchOS)
import SwiftUI
import WidgetKit

// Text alone: where the watch curves the line along the dial, it turns a symbol drawn before the words
// with the curve, so a level arrow would point down (PressureTrend's `arrow`).
/// The inline face, one line of text: the pressure's trend and the risk, or the report's age once it is
/// old.
struct PressureInlineView: View {
    /// What the face shows.
    let label: PressureWidgetLabel

    var body: some View {
        Text(label.line)
            .minimumScaleFactor(0.5)
            // A face has a fixed size, so its text grows only as far as the face holds it; VoiceOver
            // reads all of it at any size.
            .dynamicTypeSize(...DynamicTypeSize.largestFace)
            .accessibilityLabel(label.accessibilityLabel)
    }
}
#endif
