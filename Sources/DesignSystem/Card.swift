import SwiftUI

// Cards hold units, one thing a person reads or acts on as a whole (what was just logged, a panel
// that asks something); a screen's sections are parted by space and a heading, not boxes. No shadow:
// in light mode the raised white parts it from the surface, and in dark mode, where the two are close,
// a hairline does.
/// A unit of a screen on a raised background: rounded 20 points, 16 points inside, as wide as it is
/// given, its content leading.
public struct Card<Content: View>: View {
    private let content: Content
    @ScaledSpacing(.cardInset) private var inset
    @Environment(\.colorScheme) private var colorScheme

    /// A card holding `content`.
    ///
    /// - Parameter content: What the card holds.
    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(inset)
            .background(shape.fill(Color.raised))
            .overlay {
                if colorScheme == .dark {
                    shape.strokeBorder(Color.hairline, lineWidth: 1)
                }
            }
    }
}
