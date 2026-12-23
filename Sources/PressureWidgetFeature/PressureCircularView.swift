// The accessory families are iOS's and watchOS's alone; macOS builds the module without its faces.
#if os(iOS) || os(watchOS)
import SwiftUI
import WidgetKit

/// The circular face: the trend's arrow, or a clock once the report is old, over the risk, or the
/// report's age once it is old.
struct PressureCircularView: View {
    /// What the face shows.
    let label: PressureWidgetLabel

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                if let symbolName = label.faceSymbolName {
                    Image(systemName: symbolName)
                        .font(.widgetSymbol)
                        .foregroundStyle(label.age == nil ? label.tone.color : .primary)
                        .widgetAccentable()
                        .accessibilityHidden(true)
                } else {
                    Text(label.trend)
                        .font(.widgetSymbol)
                        .minimumScaleFactor(0.5)
                }
                if let caption = label.faceCaption {
                    Text(caption)
                        .font(.widgetCaption)
                        .minimumScaleFactor(0.5)
                }
            }
            .padding(WidgetSpacing.withinItem)
        }
        // A face has a fixed size, so its text grows only as far as the face holds it; VoiceOver
        // reads all of it at any size.
        .dynamicTypeSize(...DynamicTypeSize.largestFace)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.accessibilityLabel)
    }
}
#endif
