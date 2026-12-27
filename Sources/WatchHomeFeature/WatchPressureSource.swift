import SwiftUI

/// Where the watch's figure came from and when (the weather's age once it is old), when the iPhone
/// sent it, and the watch barometer's own reading.
struct WatchPressureSource: View {
    let label: WatchPressureLabel

    // The first line is spoken with the figure.
    var body: some View {
        VStack(spacing: WatchSpacing.withinItem) {
            Text(label.caption)
                .font(.watchNote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            if let sent = label.sent {
                Text(sent)
                    .font(.watchNote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(sent)
                    .accessibilityIdentifier("reportSent")
            }
            if let note = label.note {
                Text(note.text)
                    .font(.watchNote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(note.accessibilityLabel)
                    .accessibilityIdentifier("localPressure")
            }
        }
    }
}
