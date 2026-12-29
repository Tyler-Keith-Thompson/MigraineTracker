import DesignSystem
import SwiftUI

// One button for History's key and Home's, so a tap does the same and a pick looks the same on both.
/// A series in the key under a chart of all the weather, as a tile at least 44 points tall: a tap brings
/// the series forward on the plot beside any others brought forward, and another takes it out of them.
/// It is off while the plot doesn't draw the series. VoiceOver reads its name, its value and whether it is
/// picked, rather than the label.
package struct SeriesButton<Label: View>: View {
    private let series: OverlaidSeries
    private let spoken: String
    private let drawn: Set<OverlaidSeries>
    private let alignment: Alignment
    private let label: Label
    @Binding private var forward: Set<OverlaidSeries>

    /// The button of `series`.
    ///
    /// - Parameters:
    ///   - series: The series it brings forward.
    ///   - spoken: The series' value as VoiceOver says it.
    ///   - drawn: The series the plot draws.
    ///   - forward: The series brought forward, those the plot doesn't draw too.
    ///   - alignment: Where the label stands in a tile larger than it.
    ///   - label: What the tile shows.
    package init(
        _ series: OverlaidSeries, spoken: String, drawn: Set<OverlaidSeries>, forward: Binding<Set<OverlaidSeries>>,
        alignment: Alignment = .topLeading, @ViewBuilder label: () -> Label
    ) {
        self.series = series
        self.spoken = spoken
        self.drawn = drawn
        self.alignment = alignment
        self.label = label()
        _forward = forward
    }

    package var body: some View {
        Button {
            forward.formSymmetricDifference([series])
        } label: {
            label
        }
        .buttonStyle(SeriesButtonStyle(isForward: isForward, alignment: alignment))
        .disabled(!drawn.contains(series))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(series.title)
        .accessibilityValue(spoken)
        .accessibilityHint(hint)
        .accessibilityAddTraits(isForward ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(series.identifier)
    }

    // Not one picked in another period and missing in this one, whose tile is off, so it couldn't be put
    // back, and which the plot draws as if it weren't picked.
    private var isForward: Bool {
        drawn.contains(series) && forward.contains(series)
    }

    /// What a tap does, as VoiceOver says it.
    private var hint: String {
        guard drawn.contains(series) else { return "" }
        guard isForward else { return "Brings it forward on the chart" }
        return forward.intersection(drawn).count == 1 ? "Shows every line alike again" : "Takes it out of those brought forward"
    }
}

/// The measures of a series' tile a label keeps clear of.
package enum SeriesTile {
    /// How wide the outline of a picked tile is, inside its edge.
    package static let outline: CGFloat = 2
}

// Not a ChoiceButtonStyle, whose outline round each of six would weigh more than the plot over them.
/// The style of a series' button: a quiet tile, in the front blue's tint and outline while its series
/// is brought forward.
private struct SeriesButtonStyle: ButtonStyle {
    let isForward: Bool
    let alignment: Alignment

    func makeBody(configuration: Configuration) -> some View {
        Tile(configuration: configuration, isForward: isForward, alignment: alignment)
    }

    private struct Tile: View {
        let configuration: ButtonStyleConfiguration
        let isForward: Bool
        let alignment: Alignment
        @Environment(\.isEnabled) private var isEnabled
        @ScaledMinimum(44, relativeTo: .body) private var minimumHeight

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Radius.choice)
            configuration.label
                .frame(maxWidth: .infinity, minHeight: minimumHeight, maxHeight: .infinity, alignment: alignment)
                .background(shape.fill(isForward ? Color.frontTint : isEnabled ? Color.raised : Color.clear))
                .overlay(shape.strokeBorder(isForward ? Color.front : Color.clear, lineWidth: SeriesTile.outline))
                .contentShape(shape)
                .opacity(configuration.isPressed ? 0.75 : 1)
        }
    }
}
