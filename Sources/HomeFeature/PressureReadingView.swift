import DesignSystem
import SwiftUI

/// A pressure reading as the screen's one figure: the number in the reading font with its unit
/// beside it, then where it came from and when, read by VoiceOver as one sentence.
struct PressureReadingView: View {
    /// The words the reading shows.
    let label: PressureReadingLabel

    var body: some View {
        ReadingView(label.pressure, unit: label.unit, notes: [label.source, label.updated].compactMap(\.self))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label.accessibilityLabel)
            .accessibilityIdentifier("pressure")
    }
}
