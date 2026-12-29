import DesignSystem
import SwiftUI

// In a regular width (a full-screen iPad, a large iPhone held sideways) the pressure is the screen:
// the reading and its trend over the day's curve, drawn as tall as the screen leaves above the risk
// and the details, which sit in one row of cards of the same width under it, the details open, as
// there is room for them. Split View and Slide Over are compact and stack as an iPhone does.
// Rejected: two columns with larger text, which left more than half the screen empty beside a short
// risk; a second chart on Home, which would make the glance a reading of values, the history's job;
// a preview of the history, which repeats the next tab.
/// Home in a regular width: the panels at the top, the pressure and its trend, the day's curve
/// filling what `height` leaves of the screen (its line never under 160 points, the whole never under
/// two fifths of it), or in a short screen beside the pressure and the whole `height` tall
/// (ReadingAndCurveLayout), then the risk and the details side by side in cards of one width, one over
/// the other at the accessibility text sizes, then what follows them.
struct RegularHome<Panels: View, Pressure: View, Risk: View, Details: View, Footer: View, Curve: View>: View {
    /// The height the screen shows above its pinned buttons, inside its margins.
    let height: CGFloat
    /// The panels over the pressure: starting over, another kind, the words after a tap.
    @ViewBuilder let panels: Panels
    /// The reading and its trend, or what the pressure waits for.
    @ViewBuilder let pressure: Pressure
    /// The risk's card.
    @ViewBuilder let risk: Risk
    /// The details' card.
    @ViewBuilder let details: Details
    /// What follows the cards.
    @ViewBuilder let footer: Footer
    /// The day's curve or the chart of all the weather, one view, or none while there is nothing to draw.
    @ViewBuilder let curve: Curve
    @ScaledSpacing(.betweenSections) private var sectionSpacing
    @ScaledSpacing(.betweenGroups) private var gutter
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    // The curve's words grow with the text, and the room for them with it, so the line keeps its
    // least height at the accessibility sizes rather than flattening under them.
    @ScaledMetric(relativeTo: .caption) private var labelRoom = PressureCurve.labelRoom

    // The line's height rather than text's, so fixed: under it the line's turns are too close to read.
    private let minimumCurveHeight: CGFloat = 160
    // Two fifths, so on a tall screen with a long risk the curve still leads.
    private let leastShareOfHeight: CGFloat = 0.4

    var body: some View {
        FillingColumn(spacing: sectionSpacing, height: height) {
            panels
            ReadingAndCurveLayout(
                spacing: sectionSpacing,
                gutter: gutter,
                room: height,
                leastCurveHeight: max(minimumCurveHeight + 2 * labelRoom, height * leastShareOfHeight),
                prefersSideBySide: verticalSizeClass == .compact,
                allowsSideBySide: !dynamicTypeSize.isAccessibilitySize
            ) {
                pressure
                curve
            }
            .fillsColumn(minimum: 0)
            cards
            footer
        }
    }

    // Side by side, the cards' words have half the width each; at the accessibility sizes that
    // breaks words mid-line, so there they stack.
    private var cards: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: gutter))
            : AnyLayout(EqualWidthRow(gutter: gutter))
        return layout {
            risk
            details
        }
    }
}
