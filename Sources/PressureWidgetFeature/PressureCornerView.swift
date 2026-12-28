// The corner face is the watch's alone.
#if os(watchOS)
import SwiftUI
import WatchTransfer
import WidgetKit

// One thing, as the circular face shows: the curved line holds little more than "Moderate risk" on a 40 mm
// watch, so the trend and the risk don't both fit in words, and an arrow beside the risk's words would read as the risk's.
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
            PressureCornerLine(lines: label.cornerLines)
        }
        // A face has a fixed size, so its text grows only as far as the face holds it; VoiceOver
        // reads all of it at any size.
        .dynamicTypeSize(...DynamicTypeSize.largestFace)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.accessibilityLabel)
    }
}

// The watch measures the line along its curve, so ViewThatFits picks by the room each watch, and its Bold
// Text setting, leaves.
/// The corner face's curved words: the first of `lines` the curve holds whole, or the last when it holds
/// none.
struct PressureCornerLine: View {
    /// The wordings to pick from, the longest first.
    let lines: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(lines, id: \.self) { line in
                Text(line)
            }
        }
    }
}
#endif
