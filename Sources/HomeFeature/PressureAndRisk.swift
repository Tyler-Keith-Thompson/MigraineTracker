import SwiftUI

// Side by side in a regular width (a full-screen iPad, a large iPhone held sideways), where one over
// the other would leave the risk below the fold and the screen's sides empty; Split View and Slide
// Over are compact, and stack them as an iPhone does. Rejected: a sidebar, which would move the four
// screens' bar from where the iPhone has it.
// The details go under the risk, in its column: they open from the screen's summary, and the risk's
// column is where that summary ends, so they open right under what they expand on with no gap
// beside a taller pressure. Rejected: under the pressure, whose figure, curve and trend leave an
// empty stretch under the risk; under both columns, which starts below the taller one.
// One container whose layout changes with the width, rather than a stack for each, so the three keep
// their identity, and their state, when the size class changes.
/// Home's pressure, its risk and the details: in a regular width the pressure in the leading
/// column and the risk over the details in the trailing one, the two columns as wide as each other;
/// in a compact one all three one over the other, as three of the screen's sections.
struct PressureAndRisk<Pressure: View, Risk: View, Details: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let spacing: CGFloat
    @ViewBuilder let pressure: Pressure
    @ViewBuilder let risk: Risk
    @ViewBuilder let details: Details

    var body: some View {
        let layout = horizontalSizeClass == .regular
            ? AnyLayout(TwoColumnLayout(gutter: spacing, spacing: spacing))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
        layout {
            pressure
            risk
            // As wide as its column, or the screen, so the card under it is too.
            details
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
