#if os(iOS) || os(watchOS)
import SwiftUI
import WidgetKit

/// One entry on whichever face the person picked.
struct PressureWidgetEntryView: View {
    /// What the face shows.
    let entry: PressureWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        face(PressureWidgetLabel(entry, locale: locale, calendar: calendar))
            // The faces draw their own backgrounds where they have one; the system draws the Smart
            // Stack's.
            .containerBackground(Color.clear, for: .widget)
    }

    @ViewBuilder private func face(_ label: PressureWidgetLabel) -> some View {
        switch family {
        case .accessoryCircular:
            PressureCircularView(label: label)
        case .accessoryInline:
            PressureInlineView(label: label)
        #if os(watchOS)
        case .accessoryCorner:
            PressureCornerView(label: label)
        #endif
        default:
            PressureRectangularView(label: label)
        }
    }
}
#endif
