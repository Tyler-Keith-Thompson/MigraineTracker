import AllWeatherChart
import DesignSystem
import SwiftUI

// The system's segmented control: four short names that fit a row, and a control people already
// know. At the accessibility text sizes its segments would cut the names short, so the same choice
// shows as chips in a row that scrolls sideways, as the kinds and the charts do. Rejected: DesignSystem's
// choice buttons, a row of boxes as tall as a button each, which wrapped to two rows at the larger
// text sizes.
/// The control that picks how far back the charts reach: Day, Week, Month and All, a segmented
/// control, or chips at the accessibility text sizes.
struct HistoryPeriodPicker: View {
    /// The period the charts show.
    @Binding var selection: HistoryPeriod
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ChipRow {
                ForEach(HistoryPeriod.allCases, id: \.self) { period in
                    Button {
                        selection = period
                    } label: {
                        Text(period.title)
                    }
                    .buttonStyle(.chip(isSelected: period == selection))
                    .accessibilityLabel(period.title)
                    .accessibilityHint(hint)
                    .accessibilityAddTraits(period == selection ? .isSelected : [])
                }
            }
            .accessibilityIdentifier("historyPeriodChips")
        } else {
            Picker("Period", selection: $selection) {
                ForEach(HistoryPeriod.allCases, id: \.self) { period in
                    Text(period.title)
                        .tag(period)
                }
            }
            .pickerStyle(.segmented)
            .tint(Color.front)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Period")
            .accessibilityHint(hint)
            .accessibilityIdentifier("historyPeriod")
        }
    }

    private var hint: String { "Charts the past day, week or month, or all time" }
}
