import DesignSystem
import SwiftUI

/// The chips that pick the one chart the history screen draws: "Pressure", "Barometer",
/// "Temperature", "Humidity", "Air", with "All weather" first while the person tries it, in one row that scrolls sideways where they don't fit.
///
/// The chosen one differs by more than its color: a fill and a thicker outline, and VoiceOver's
/// "selected".
struct HistorySeriesPicker: View {
    /// The series a person can pick among, in order.
    let offered: [HistorySeries]
    /// The person's pick, shown while `offered` holds it (``HistorySeries/resolved(among:)``).
    @Binding var selection: HistorySeries

    var body: some View {
        ChipRow {
            ForEach(offered, id: \.self) { series in
                chip(series)
            }
        }
    }

    private func chip(_ series: HistorySeries) -> some View {
        let isSelected = series == selection.resolved(among: offered)
        return Button {
            selection = series
        } label: {
            Text(series.title)
        }
        .buttonStyle(.chip(isSelected: isSelected))
        .accessibilityLabel(series.title)
        .accessibilityHint(series.hint)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("historySeries")
    }
}
