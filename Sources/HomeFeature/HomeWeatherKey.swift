import AllWeatherChart
import DesignSystem
import SwiftUI

// Tiles of one width rather than words that flow, each value on one line whatever it is, so nothing moves
// as a finger changes the values. A value too wide for its tile shrinks rather than wraps, which would move
// the screen under the finger; at the accessibility sizes, where shrinking would undo the size asked for,
// fewer columns hold it whole.
/// The key under Home's chart of all the weather: a tile a series, its symbol in its color over its value,
/// each a button that brings its series forward on the plot (`SeriesButton`). All stand in one row where
/// each gets the width of a target, else in two; at the accessibility text sizes the value stands beside its
/// symbol, two tiles to a row and one at the largest three.
struct HomeWeatherKey: View {
    /// The series, in the order the chart names them.
    let entries: [AllWeatherWords.CompactEntry]
    /// The series brought forward, or empty while all are at full strength.
    @Binding var forward: Set<OverlaidSeries>
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var spacing
    @ScaledMinimum(44, relativeTo: .footnote) private var minimumWidth
    // One box for every symbol, whose own sizes differ, so the values stand on one line.
    @ScaledMetric(relativeTo: .footnote) private var symbolSize: CGFloat = 18

    var body: some View {
        TileGrid(columns: columns, minimumWidth: minimumWidth, spacing: spacing) {
            ForEach(entries, id: \.series) { entry in
                SeriesButton(entry.series, spoken: entry.spoken, drawn: drawn, forward: $forward, alignment: isBeside ? .leading : .center) {
                    label(entry)
                }
            }
        }
    }

    private var drawn: Set<OverlaidSeries> {
        Set(entries.filter(\.isDrawn).map(\.series))
    }

    /// Whether each value stands beside its symbol rather than under it.
    private var isBeside: Bool { dynamicTypeSize.isAccessibilitySize }

    /// The columns to pick from, the most first.
    private var columns: [Int] {
        if dynamicTypeSize >= .accessibility3 { return [1] }
        return isBeside ? [2] : [entries.count, (entries.count + 1) / 2]
    }

    @ViewBuilder private func label(_ entry: AllWeatherWords.CompactEntry) -> some View {
        if isBeside {
            HStack(spacing: spacing) {
                symbol(entry)
                value(entry)
            }
            .padding(.withinItem)
        } else {
            VStack(spacing: 0) {
                symbol(entry)
                value(entry)
            }
            // The outline of a picked tile and no more, as an iPhone SE's tiles are little wider than the values.
            .padding(.horizontal, SeriesTile.outline)
        }
    }

    private func symbol(_ entry: AllWeatherWords.CompactEntry) -> some View {
        Image(systemName: entry.series.symbolName)
            .fontWeight(.semibold)
            .foregroundStyle(entry.isDrawn ? entry.series.color : Color.inkMuted)
            .font(.footnoteRegular)
            .frame(width: symbolSize, height: symbolSize)
            .accessibilityHidden(true)
    }

    private func value(_ entry: AllWeatherWords.CompactEntry) -> some View {
        Text(entry.value)
            .font(.footnoteRegular.monospacedDigit())
            .foregroundStyle(entry.isCurrent ? Color.ink : Color.inkMuted)
            .lineLimit(isBeside ? nil : 1)
            .minimumScaleFactor(0.6)
    }
}
