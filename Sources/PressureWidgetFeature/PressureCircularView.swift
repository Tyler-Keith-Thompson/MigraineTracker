// The accessory families are iOS's and watchOS's alone; macOS builds the module without its faces.
#if os(iOS) || os(watchOS)
import SwiftUI
import WidgetKit

/// The circular face, which shows one thing under its symbol and names it: the migraine risk, or the
/// pressure's trend when the report has no risk, or the report's age once it is old.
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
                        .foregroundStyle(label.age == nil ? label.faceTone.color : .primary)
                        .widgetAccentable()
                        .accessibilityHidden(true)
                }
                if let caption = label.faceCaption {
                    Text(caption)
                        .font(.widgetCaption)
                        .multilineTextAlignment(.center)
                        // One line under a symbol, or a small text size breaks "Moderate" in two.
                        .lineLimit(label.faceSymbolName == nil ? nil : 1)
                        .minimumScaleFactor(0.5)
                } else {
                    Text(label.trend)
                        .font(.widgetSymbol)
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
