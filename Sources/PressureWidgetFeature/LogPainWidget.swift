#if os(iOS) || os(watchOS)
import SwiftUI
import WidgetKit

// In this module rather than one of its own: it shares the pressure widget's type, colors and store, and
// a module's tests each take a simulator target. A widget of its own rather than a button on the
// rectangular pressure face, which its three lines fill.
/// The Smart Stack's log button: one tap logs the person's main kind of pain, starting now, without opening
/// the app.
///
/// For two hours after pain of that kind is logged on the watch, from here, the app or Siri, it says so in
/// the button's place, and a tap opens the app, where another can be logged. An entry that couldn't be saved
/// says so over the button. It needs watchOS 27, where the button's intent can run in the watch app.
@available(anyAppleOS 27.0, *)
public struct LogPainWidget: Widget {
    /// The name the system keeps the widget under.
    private static let kind = "LogPainWidget"

    /// The widget.
    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: LogPainProvider()) { entry in
            LogPainView(face: entry.face)
                .containerBackground(Color.clear, for: .widget)
        }
        .configurationDisplayName("Log pain")
        .description("Log your main kind of pain with one tap, without opening Headfront.")
        .supportedFamilies([.accessoryRectangular])
    }
}
#endif
