import AllWeatherChart
import DesignSystem
import SwiftUI

// Columns of one width rather than words that flow, so nothing moves as a finger changes the values. A
// value too wide for its column shrinks rather than wraps, which would move the screen under the finger;
// at the accessibility sizes, where shrinking would undo the size asked for, fewer columns hold it whole.
/// The key under Home's chart of all the weather: each series' symbol in its color beside its value, four
/// to a row, two at the accessibility text sizes and one at the largest three, or all in one row. Hidden from VoiceOver, which hears
/// every value by name from the chart.
struct HomeWeatherKey: View {
    /// The series, in the order the chart names them.
    let entries: [AllWeatherWords.CompactEntry]
    /// Whether they all stand in one row, where the width holds them.
    let isOneRow: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var spacing
    @ScaledMetric(relativeTo: .footnote) private var symbolWidth: CGFloat = 18

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(rows, id: \.first?.series) { row in
                HStack(alignment: .firstTextBaseline, spacing: spacing) {
                    ForEach(row, id: \.series) { entry in
                        item(entry)
                    }
                    // A short last row's values stand under those over them.
                    ForEach(row.count ..< columns, id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(true)
    }

    private var columns: Int {
        if dynamicTypeSize >= .accessibility3 { return 1 }
        if dynamicTypeSize.isAccessibilitySize { return 2 }
        return isOneRow ? max(entries.count, 1) : 4
    }

    private var rows: [[AllWeatherWords.CompactEntry]] {
        stride(from: 0, to: entries.count, by: columns).map { Array(entries[$0 ..< min($0 + columns, entries.count)]) }
    }

    private func item(_ entry: AllWeatherWords.CompactEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            Image(systemName: entry.series.symbolName)
                .fontWeight(.semibold)
                .foregroundStyle(entry.series.color)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            Text(entry.value)
                .foregroundStyle(entry.isCurrent ? Color.ink : Color.inkMuted)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.6)
                .accessibilityIdentifier(entry.series.identifier)
        }
        .font(.footnoteRegular.monospacedDigit())
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
