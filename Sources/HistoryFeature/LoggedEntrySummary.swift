import DesignSystem
import MigraineLog
import SwiftUI

/// What a row of the history's list says of one entry, in large text read as one item: its kind
/// ("Migraine", "Joint pain in the knees"), then the day and the time it started.
struct LoggedEntrySummary: View {
    /// The entry the row lists.
    let entry: MigraineEntry
    /// How the day it started on is written.
    let day: Date.FormatStyle
    /// How the time it started at is written.
    let timeOfDay: Date.FormatStyle
    @ScaledMetric(relativeTo: .title2) private var lineSpacing: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            Text(entry.kind.title)
                .font(.title2Bold)
            Text(entry.start.formatted(day))
                .font(.title2Regular)
            Text(entry.start.formatted(timeOfDay))
                .font(.title2Regular)
        }
        .foregroundStyle(Color.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
