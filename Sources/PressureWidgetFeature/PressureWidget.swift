#if os(iOS) || os(watchOS)
import SwiftUI
import WidgetKit

// A module of its own rather than in the widget extension, so the tests reach the faces: the watch
// simulator's for the corner, and the iOS simulator's snapshots for the others, as swift-snapshot-
// testing draws no images on watchOS. It builds for every platform, as WatchHomeFeature does; macOS,
// which has no accessory faces, builds the words and the timeline alone.

/// The watch's complications and Smart Stack widget: the sea-level pressure's trend in large type,
/// and the migraine risk for the next 24 hours.
///
/// They show the newest report the watch app kept from the iPhone (`PressureReportStore` in
/// WatchTransfer). Once the report is more than three hours old they say how old. Before the first
/// report they show "--". Each face reads as one sentence to VoiceOver.
public struct PressureWidget: Widget {
    /// The name the system keeps the widget under.
    private static let kind = "PressureWidget"

    /// The widget.
    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: PressureWidgetProvider()) { entry in
            PressureWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Pressure and migraine risk")
        .description("Whether the pressure is rising or falling, and your migraine risk for the next 24 hours.")
        .supportedFamilies(Self.families)
    }

    /// The faces the widget offers: every accessory face the platform has.
    private static var families: [WidgetFamily] {
        #if os(watchOS)
        [.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner]
        #else
        [.accessoryCircular, .accessoryRectangular, .accessoryInline]
        #endif
    }
}
#endif
