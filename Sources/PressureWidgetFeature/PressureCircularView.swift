// The accessory families are iOS's and watchOS's alone; macOS builds the module without its faces.
#if os(iOS) || os(watchOS)
import SwiftUI
import WidgetKit

/// The circular face, which shows one thing under its symbol and names it: the migraine risk, or the
/// pressure's trend when the report has no risk, or the report's age once it is old. Each part lies whole
/// in the circle the watch shows (``CircularFaceBox``).
struct PressureCircularView: View {
    /// What the face shows.
    let label: PressureWidgetLabel

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            // Read, as it differs from watch to watch: 42 points across on a 40 mm one, 51 on a 49 mm one.
            GeometryReader { face in
                let diameter = min(face.size.width, face.size.height)
                ZStack(alignment: .top) {
                    if let symbolName = label.faceSymbolName {
                        Image(systemName: symbolName)
                            .font(.widgetSymbol(filling: .symbol, across: diameter))
                            .foregroundStyle(label.age == nil ? label.faceTone.color : .primary)
                            .widgetAccentable()
                            .accessibilityHidden(true)
                            .placed(in: .symbol, across: diameter)
                    }
                    if let caption = label.faceCaption {
                        Text(caption)
                            .font(.widgetCaption)
                            .multilineTextAlignment(.center)
                            // One line under a symbol, or a small text size breaks "Moderate" in two.
                            .lineLimit(label.faceSymbolName == nil ? 2 : 1)
                            // Enough for "Moderate" at the largest size on the smallest watch.
                            .minimumScaleFactor(0.4)
                            .placed(in: captionBox, across: diameter)
                    } else {
                        Text(label.trend)
                            .font(.widgetSymbol)
                            .placed(in: .alone, across: diameter)
                    }
                }
                .frame(width: diameter, height: diameter, alignment: .top)
                .frame(width: face.size.width, height: face.size.height)
            }
        }
        // A face has a fixed size, so its text grows only as far as the face holds it; VoiceOver
        // reads all of it at any size.
        .dynamicTypeSize(...DynamicTypeSize.largestFace)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.accessibilityLabel)
    }

    /// The box the caption takes, by whether it is under a symbol and whether it is the age.
    private var captionBox: CircularFaceBox {
        guard label.faceSymbolName != nil else { return .alone }
        return label.age == nil ? .words : .age
    }
}

extension View {
    /// The view fitted to `box` on a face `diameter` points across, in a stack aligned to the face's top.
    fileprivate func placed(in box: CircularFaceBox, across diameter: CGFloat) -> some View {
        frame(width: box.width * diameter, height: box.height * diameter)
            .padding(.top, box.top * diameter)
    }
}
#endif
