import SwiftUI

extension View {
    /// Holds the view to the width a line of text reads well at, centered in what's wider, as UIKit's
    /// readable content guide does: about 672 points at the default text size on an iPad, growing
    /// with Dynamic Type until, at the accessibility sizes, it is wider than any screen. In a compact
    /// width (an iPhone, or an iPad in Split View or Slide Over) it changes nothing.
    ///
    /// - Returns: The view, no wider than the readable width.
    public func readableContentWidth() -> some View {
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
