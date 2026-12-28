import DesignSystem
import SwiftUI

/// Carries the bounds of the callout that says a migraine was added up to the charts' column, or nil
/// while none shows. The moment's callout, under which nothing may move while a finger scrubs, never
/// sets it.
struct AddedCalloutBoundsKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

extension View {
    /// Makes room under this chart while the callout of a migraine added hangs past its foot by more
    /// than `spacing`, the gap to what follows it, so the callout never covers the toggles there.
    /// Where the callout already ends within the gap, nothing moves.
    func roomUnderAddedCallout(spacing: CGFloat) -> some View {
        modifier(RoomUnderAddedCallout(spacing: spacing))
    }
}

// The one state in the callout's layout: its height follows the plot, which only Swift Charts' own
// layout says, so it is measured where it stands and the room added under the chart after. The room
// is outside what is measured, so it never changes the measure. Rejected: smaller buttons or shorter
// words in the callout to fit, and the callout in the column at every text size (away from the
// moment the person tapped).
private struct RoomUnderAddedCallout: ViewModifier {
    let spacing: CGFloat
    /// How far the callout reaches past the chart's foot.
    @State private var overhang: CGFloat = 0
    /// Between the callout and what follows it, where room is made.
    @ScaledSpacing(.betweenItems) private var clearance

    func body(content: Content) -> some View {
        content
            .backgroundPreferenceValue(AddedCalloutBoundsKey.self) { bounds in
                GeometryReader { geometry in
                    let measured = bounds.map { geometry[$0].maxY - geometry.size.height } ?? 0
                    Color.clear
                        .onChange(of: measured, initial: true) { overhang = measured }
                }
            }
            .padding(.bottom, overhang > spacing ? overhang - spacing + clearance : 0)
    }
}
