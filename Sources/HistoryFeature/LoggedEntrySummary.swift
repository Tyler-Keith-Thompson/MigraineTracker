import DesignSystem
import MigraineLog
import SwiftUI

/// What a row of the history's list says of one entry, in large text read as one item: its kind
/// ("Migraine", "Joint pain in the knees"), then the day and the time it started, and what came
/// before it once the person says ("Before it: poor sleep, stress"); beside the kind, once the log
/// holds more than migraines, the symbol its marks on the charts carry, in their color.
struct LoggedEntrySummary: View {
    /// The entry the row lists.
    let entry: MigraineEntry
    /// How the day it started on is written.
    let day: Date.FormatStyle
    /// How the time it started at is written.
    let timeOfDay: Date.FormatStyle
    /// Whether the row shows its kind's symbol: while the log holds a kind other than a migraine.
    let showsSymbol: Bool
    @ScaledMetric(relativeTo: .title2) private var lineSpacing: CGFloat = 4
    @ScaledMetric(relativeTo: .title2) private var symbolSpacing: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: symbolSpacing) {
                // Decoration: the words beside it already name the kind (PainMarkSymbol hides it).
                if showsSymbol {
                    PainMarkSymbol(style: PainMarkStyle(entry.kind.category))
                }
                Text(entry.kind.title)
                    .font(.title2Bold)
            }
            Text(entry.start.formatted(day))
                .font(.title2Regular)
            Text(entry.start.formatted(timeOfDay))
                .font(.title2Regular)
            if !entry.triggers.isEmpty {
                Text("Before it: \(entry.triggers.names.joined(separator: ", "))")
                    .font(.title2Regular)
            }
        }
        .foregroundStyle(Color.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
