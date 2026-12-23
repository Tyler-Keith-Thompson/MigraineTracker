import SwiftUI

// The scale is iOS's own at every Dynamic Type size: body text at the body style (17 points at the
// default size), a section's heading at title 3, a screen's one title at title, notes at footnote,
// and one figure larger, the reading. Larger text came from the person's text size setting, not
// from the app's defaults, so a screen holds what it is for without scrolling. Figures and headings
// are SF Pro Rounded, words SF Pro; every figure takes monospaced digits where it is drawn, so a
// changing number doesn't shift. No style is all caps.
extension Font {
    /// A screen's one title, scaled with Dynamic Type from the title style.
    public static let screenTitle = Font.system(.title, design: .rounded, weight: .bold)
    /// The heading over a section of a screen, and a sentence that answers a tap, scaled with Dynamic
    /// Type from the title 3 style.
    public static let sectionHeading = Font.system(.title3, design: .rounded, weight: .semibold)
    /// Body text, scaled with Dynamic Type from the body style.
    public static let bodyRegular = Font.system(.body)
    /// Body text that stands out from the words around it, such as a button's label or the words of
    /// a level, scaled with Dynamic Type from the headline style.
    public static let bodyEmphasized = Font.system(.headline, design: .rounded)
    /// A note beside the content: when it was read, where from, that something is on its way.
    /// Scaled with Dynamic Type from the footnote style.
    public static let footnoteRegular = Font.system(.footnote)
    /// The smallest words a screen writes, such as a tab's name or a chart's label, scaled with
    /// Dynamic Type from the caption style.
    public static let captionRegular = Font.system(.caption)
}

extension View {
    /// Sets the reading font: a screen's one figure, read at a glance, in large heavy rounded type
    /// with monospaced digits that grows with Dynamic Type as the large title style does.
    ///
    /// - Returns: The view, drawing its text in the reading font.
    public func readingFont() -> some View {
        modifier(ReadingFont())
    }
}

// A modifier rather than a Font: the system text styles stop at the large title, so the size is a
// @ScaledMetric, which only a view can hold. About 1.4 times the large title's 34 points, so the
// figure is the screen's one memorable thing and the rest of the screen still fits beside it.
private struct ReadingFont: ViewModifier {
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 48

    // A size of its own, though it scales: a11y-check reads `.font(.system(size:))` as a fixed size
    // whatever the size is, and can't see that this one is a @ScaledMetric.
    private var font: Font {
        .system(size: size, weight: .heavy, design: .rounded).monospacedDigit()
    }

    func body(content: Content) -> some View {
        content.font(font)
    }
}
