import SwiftUI

extension View {
    /// Holds running prose (a paragraph or a note of a sentence or more) to the width a line of text
    /// reads well at, centered in what's wider, as UIKit's readable content guide does: about 672
    /// points at the default text size, growing with Dynamic Type until, at the accessibility sizes,
    /// it is wider than any screen. It applies in a regular width (an iPad, a large iPhone held
    /// sideways); in a compact one (an iPhone held upright, an iPad in Split View or Slide Over) it
    /// changes nothing.
    ///
    /// Only for prose: lists and rows, charts, chip rows, segmented controls and cards in a grid
    /// span the width between the margins, so their trailing ends meet the trailing margin. A
    /// screen's pinned actions take `pinnedActionWidth()`.
    ///
    /// - Returns: The view, no wider than the readable width.
    public func readableContentWidth() -> some View {
        modifier(ReadableContentWidth())
    }

    // The readable width rather than the margins': a capsule over a whole iPad's width, or a large
    // iPhone's held sideways, reads as a bar rather than a button, and a thumb has far to go to its
    // middle. Rejected: a cap in PrimaryButtonStyle itself, which would also narrow a primary button
    // inside a card or a panel, where it spans what holds it; a fixed number of points, which
    // wouldn't grow with the words.
    /// Holds a screen's pinned actions (its main button and the quieter ones under it) to the readable
    /// width, centered, in a regular width, as `readableContentWidth()` holds prose; in a compact
    /// width they span the width between the margins.
    ///
    /// - Returns: The view, no wider than the readable width in a regular width.
    public func pinnedActionWidth() -> some View {
        modifier(ReadableContentWidth())
    }
}

// A modifier rather than a constant: the width grows with the text, as a @ScaledMetric, which only a
// view can hold. 672 is the width UIKit's readable content guide gives a regular-width iPad at the
// default text size.
// The cap applies in a regular width alone, through the frame's value rather than an `if`, so a
// change of size class (Split View) keeps the content's identity and state; in a compact width the
// frames take every point offered, leaving an iPhone's layout as it was.
private struct ReadableContentWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 672

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: horizontalSizeClass == .regular ? width : .infinity)
            .frame(maxWidth: .infinity)
    }
}
