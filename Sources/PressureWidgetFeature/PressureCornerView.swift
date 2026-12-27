// The corner face is the watch's alone.
#if os(watchOS)
import SwiftUI
import WatchTransfer
import WidgetKit

// One thing, as the circular face shows: the curved line holds about 16 characters, so the trend and the
// risk don't both fit in words, and an arrow beside the risk's words would read as the risk's.
/// The corner face: the circular face's symbol in the corner, the risk's, the trend's arrow or a clock,
/// with the words that name it curved along the dial beside it.
struct PressureCornerView: View {
    /// What the face shows.
    let label: PressureWidgetLabel

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let symbolName = label.faceSymbolName {
                Image(systemName: symbolName)
                    .font(.widgetSymbol)
                    .foregroundStyle(label.age == nil ? label.faceTone.color : .primary)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            } else {
                Text(PressureReport.placeholder)
                    .font(.widgetSymbol)
            }
        }
        .widgetLabel {
            Text(label.cornerLine)
        }
        // A face has a fixed size, so its text grows only as far as the face holds it; VoiceOver
        // reads all of it at any size.
        .dynamicTypeSize(...DynamicTypeSize.largestFace)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.accessibilityLabel)
    }
}
#endif
