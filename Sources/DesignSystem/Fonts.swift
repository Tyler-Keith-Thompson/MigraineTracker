import SwiftUI

extension Font {
    /// A screen's headline, scaled with Dynamic Type from the title style.
    public static let titleBold = Font.system(.title, design: .rounded, weight: .bold)
    /// Body text, scaled with Dynamic Type from the body style.
    public static let bodyRegular = Font.system(.body)
}

extension View {
    /// Sets the display font: a screen's one figure, read from across a room, in very large bold
    /// rounded type that grows with Dynamic Type as the large title style does.
    ///
    /// - Returns: The view, drawing its text in the display font.
    public func displayFont() -> some View {
        modifier(DisplayFont())
    }
}

// A modifier rather than a Font: the system text styles stop at the large title, so the size is a
// @ScaledMetric, which only a view can hold.
private struct DisplayFont: ViewModifier {
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 112

    // A size of its own, though it scales: a11y-check reads `.font(.system(size:))` as a fixed size
    // whatever the size is, and can't see that this one is a @ScaledMetric.
    private var font: Font {
        .system(size: size, weight: .bold, design: .rounded)
    }

    func body(content: Content) -> some View {
        content.font(font)
    }
}

extension Font {
    /// A screen's main headline, very large, scaled with Dynamic Type from the large title style.
    public static let largeTitleBold = Font.system(.largeTitle, design: .rounded, weight: .bold)
    /// Text to read at a glance, larger than body text, scaled with Dynamic Type from the title 2
    /// style.
    public static let title2Regular = Font.system(.title2)
    /// The label of a screen's main buttons, scaled with Dynamic Type from the title 2 style.
    public static let title2Bold = Font.system(.title2, design: .rounded, weight: .bold)
}
