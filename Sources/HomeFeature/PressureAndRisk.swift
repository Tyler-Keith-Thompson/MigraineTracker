import SwiftUI

// Side by side in a regular width, a full-screen iPad's, where one over the other would leave the
// risk below the fold and the screen's sides empty; Split View and Slide Over are compact, and stack
// them as an iPhone does. Rejected: a sidebar, which would move the four screens' bar from where the
// iPhone has it.
// One container whose layout changes with the width, rather than a stack for each, so the pressure
// and the risk keep their identity, and their state, when the size class changes.
/// Home's pressure, then its risk: one beside the other in a regular width, each half of it, and
/// one over the other in a compact one, as two of the screen's sections.
struct PressureAndRisk<Pressure: View, Risk: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let spacing: CGFloat
    @ViewBuilder let pressure: Pressure
    @ViewBuilder let risk: Risk

    var body: some View {
        let isRegular = horizontalSizeClass == .regular
        let layout = isRegular
            ? AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
        layout {
            pressure
                .frame(maxWidth: isRegular ? .infinity : nil)
            risk
                .frame(maxWidth: isRegular ? .infinity : nil)
        }
    }
}
