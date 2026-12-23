import SwiftUI

extension View {
    /// Holds running prose (a paragraph or a note of a sentence or more) to the width a line of text
    /// reads well at in a regular width, as `readableContentWidth()` does, but at the leading edge
    /// rather than centered, so it starts at the same edge as the screen's title, inside whatever it
    /// sits in; in a compact width it changes nothing.
    ///
    /// Only for prose: lists and rows, charts, chip rows, segmented controls and cards in a grid span
    /// the width between the margins; a screen's pinned actions take `pinnedActionWidth()`.
    ///
    /// - Returns: The view, no wider than the readable width, at the leading edge.
    public func leadingReadableWidth() -> some View {
        modifier(LeadingReadableWidth())
    }
}

// The width is readableContentWidth()'s. Both frames lead: content narrower than the readable width,
// such as a note's last line, would otherwise stand centered within it, off the title's edge.
private struct LeadingReadableWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 672

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: horizontalSizeClass == .regular ? width : .infinity, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
