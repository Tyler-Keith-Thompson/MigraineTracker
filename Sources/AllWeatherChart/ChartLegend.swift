import DesignSystem
import SwiftUI

/// The legend of a history chart: a small drawing of each thing on it that needs explaining beside a line or
/// two on what it is, the drawing over the words at the accessibility text sizes.
package struct ChartLegend: View {
    /// What it says, and of what.
    package let words: ChartLegendWords
    @ScaledSpacing(.betweenItems) private var rowSpacing

    /// The legend saying `words`.
    package init(_ words: ChartLegendWords) {
        self.words = words
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            ForEach(words.rows, id: \.self) { row in
                ChartLegendRow(lines: row.lines) { sample(row.drawing) }
            }
            if let health = words.health {
                healthRows(health)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chartLegend")
    }

    @ViewBuilder private func sample(_ drawing: ChartLegendWords.Drawing) -> some View {
        switch drawing {
        case .line(let line): LineSample(line: line)
        case .height: symbol("mountain.2")
        }
    }

    @ViewBuilder private func healthRows(_ words: HealthLegendWords) -> some View {
        ForEach(words.quantities, id: \.self) { quantity in
            ChartLegendRow(lines: words.marks(of: quantity)) {
                HealthMarkSample(quantity: quantity, part: .marks(besideUsual: words.holdsUsual))
            }
        }
        if words.holdsUsual {
            ChartLegendRow(lines: words.usual) {
                ForEach(words.quantities, id: \.self) { HealthMarkSample(quantity: $0, part: .usual) }
            }
        }
        ChartLegendRow(lines: [words.touch, words.reason]) { symbol("hand.tap") }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.bodyRegular)
            .foregroundStyle(Color.inkMuted)
            .accessibilityHidden(true)
    }
}

/// One row of a legend: its lines beside its drawing, which VoiceOver passes over, reading the lines as one.
private struct ChartLegendRow<Sample: View>: View {
    let lines: [String]
    @ViewBuilder let sample: Sample
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var spacing
    @ScaledSpacing(.betweenItems) private var wordSpacing
    // The room the drawing takes, the same in each row, so the words line up.
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 40
    @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 28

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .center, spacing: wordSpacing))
        layout {
            HStack(spacing: spacing) { sample }
                .frame(width: width, height: height)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines, id: \.self) { InlineNote($0) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
