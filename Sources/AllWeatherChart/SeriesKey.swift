import DesignSystem
import SwiftUI

/// The key under the chart of all the weather: an entry a series, with its symbol, its name and its real
/// value, each a button that brings its series forward on the plot beside any others brought forward, or,
/// tapped again, takes it out of them; with none left all are at full strength. Two entries to a
/// row, three in a regular width and one at the accessibility text sizes.
package struct SeriesKey: View {
    /// The entries, in the order they are read.
    package let entries: [Entry]
    /// The series brought forward, those the plot doesn't draw too, or empty while all are at full strength.
    @Binding package var forward: Set<OverlaidSeries>
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ScaledSpacing(.withinItem) private var spacing

    /// The key of `entries`, bringing forward the series `forward` holds.
    package init(entries: [Entry], forward: Binding<Set<OverlaidSeries>>) {
        self.entries = entries
        _forward = forward
    }

    package var body: some View {
        VStack(spacing: spacing) {
            ForEach(rows, id: \.first?.series) { row in
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(row, id: \.series) { entry in
                        button(entry)
                    }
                    // A short last row's entries stay as wide as the rest.
                    ForEach(row.count ..< columns, id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var columns: Int {
        dynamicTypeSize.isAccessibilitySize ? 1 : horizontalSizeClass == .regular ? 3 : 2
    }

    private var rows: [[Entry]] {
        stride(from: 0, to: entries.count, by: columns).map { Array(entries[$0 ..< min($0 + columns, entries.count)]) }
    }

    private func button(_ entry: Entry) -> some View {
        let isForward = isForward(entry)
        return Button {
            forward.formSymmetricDifference([entry.series])
        } label: {
            SeriesKeyLabel(entry: entry)
        }
        .buttonStyle(SeriesKeyButtonStyle(isForward: isForward))
        .disabled(!entry.isDrawn)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.series.title)
        .accessibilityValue(entry.spoken)
        .accessibilityHint(hint(of: entry))
        .accessibilityAddTraits(isForward ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(entry.series.identifier)
    }

    // Not one picked in another period and missing in this one, whose tile is off, so it couldn't be put
    // back, and which the plot draws as if it weren't picked.
    private func isForward(_ entry: Entry) -> Bool {
        entry.isDrawn && forward.contains(entry.series)
    }

    /// What a tap on `entry` does, as VoiceOver says it.
    private func hint(of entry: Entry) -> String {
        guard entry.isDrawn else { return "" }
        guard isForward(entry) else { return "Brings it forward on the chart" }
        return entries.filter(isForward).count == 1 ? "Shows every line alike again" : "Takes it out of those brought forward"
    }
}

extension SeriesKey {
    /// One series in the key.
    package struct Entry: Equatable {
        /// The series named.
        package let series: OverlaidSeries
        /// Its value with its unit, the newest or the one at the moment selected: "52°F", "No reading", or
        /// "No data" for a series with nothing in the period.
        package let value: String
        /// When the value was, where the header over the chart doesn't say: "Dec 15"; nil otherwise.
        package let time: String?
        /// What is usual for the person, under the value.
        package var usual = Usual.none
        /// The value as VoiceOver says it.
        package let spoken: String
        /// Whether the plot draws the series, so it can be brought forward.
        package let isDrawn: Bool
    }

    /// The line under a value that says what is usual for the person.
    package enum Usual: Equatable {
        /// No line, as for the weather, or with too few days for any usual value.
        case none
        // So the chart's key keeps its height as a finger crosses a night that wasn't recorded.
        /// An empty line, for a moment with nothing to compare in a series that has usual values.
        case blank
        /// The usual value: "usual 52".
        case value(String)
    }
}

/// What an entry of the key shows: its symbol beside its name, over its value, when that was and what is
/// usual.
private struct SeriesKeyLabel: View {
    let entry: SeriesKey.Entry
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 24
    @ScaledMetric(relativeTo: .footnote) private var sampleWidth: CGFloat = 12
    // Half the height of a small letter, so the piece of line stands beside the word's middle.
    @ScaledMetric(relativeTo: .footnote) private var sampleRise: CGFloat = 4
    private let sampleThickness: CGFloat = 1
    @ScaledSpacing(.withinItem) private var spacing

    var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            Image(systemName: entry.series.symbolName)
                .font(.bodyEmphasized)
                .foregroundStyle(entry.isDrawn ? entry.series.color : Color.inkMuted)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.series.title)
                    .font(.footnoteRegular)
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if entry.time == nil {
                    // Alone rather than fitted, as the lines' values are at each moment a finger crosses.
                    value
                } else {
                    // Beside the value where both fit on a line, under it otherwise, as a week's dates are.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: spacing) {
                            value
                            time
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            value
                            time
                        }
                    }
                }
                usual
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
    }

    private var value: some View {
        Text(entry.value)
            .font(entry.isDrawn ? .bodyEmphasized.monospacedDigit() : .bodyRegular)
            .foregroundStyle(entry.isDrawn ? Color.ink : Color.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    // A piece of the plot's thin line before the word, so the key says what that line is.
    @ViewBuilder private var usual: some View {
        switch entry.usual {
        case .none: EmptyView()
        case .blank: usualLine("usual").hidden()
        case .value(let words): usualLine(words)
        }
    }

    private func usualLine(_ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            Rectangle()
                .fill(entry.series.color)
                .frame(width: sampleWidth, height: sampleThickness)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + sampleRise }
            Text(words)
                .font(.footnoteRegular.monospacedDigit())
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var time: some View {
        if let time = entry.time {
            Text(time)
                .font(.footnoteRegular.monospacedDigit())
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// Not a ChoiceButtonStyle, whose outline round each of six would weigh more than the plot over them.
/// The style of an entry of the key: a quiet tile, in the front blue's tint and outline while its series
/// is brought forward.
private struct SeriesKeyButtonStyle: ButtonStyle {
    let isForward: Bool

    func makeBody(configuration: Configuration) -> some View {
        Tile(configuration: configuration, isForward: isForward)
    }

    private struct Tile: View {
        let configuration: ButtonStyleConfiguration
        let isForward: Bool
        @Environment(\.isEnabled) private var isEnabled
        @ScaledMinimum(44, relativeTo: .body) private var minimumHeight

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Radius.choice)
            configuration.label
                .padding(.withinItem)
                .frame(maxWidth: .infinity, minHeight: minimumHeight, maxHeight: .infinity, alignment: .topLeading)
                .background(shape.fill(isForward ? Color.frontTint : isEnabled ? Color.raised : Color.clear))
                .overlay(shape.strokeBorder(isForward ? Color.front : Color.clear, lineWidth: 2))
                .contentShape(shape)
                .opacity(configuration.isPressed ? 0.75 : 1)
        }
    }
}
