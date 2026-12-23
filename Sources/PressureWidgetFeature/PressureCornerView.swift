// The corner face is the watch's alone.
#if os(watchOS)
import SwiftUI
import WidgetKit

/// The corner face: the trend's arrow, or a clock once the report is old, in the corner, with the
/// inline face's line curved along the dial beside it.
struct PressureCornerView: View {
    /// What the face shows.
    let label: PressureWidgetLabel

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let symbolName = label.faceSymbolName {
                Image(systemName: symbolName)
                    .font(.widgetSymbol)
                    .foregroundStyle(label.age == nil ? label.tone.color : .primary)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            } else {
                Text("--")
                    .font(.widgetSymbol)
            }
        }
        .widgetLabel {
            Text(label.line)
        }
        // A face has a fixed size, so its text grows only as far as the face holds it; VoiceOver
        // reads all of it at any size.
        .dynamicTypeSize(...DynamicTypeSize.largestFace)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.accessibilityLabel)
    }
}
#endif
