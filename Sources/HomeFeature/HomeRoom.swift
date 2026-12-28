import SwiftUI

// Told by the height alone rather than by whether the content fits: a column that measured its
// content would close its gaps up as the person opened the details, and open them as they closed.
// Rejected: ViewThatFits over two layouts, which builds the whole column twice, and a smaller
// figure or text, as the person picked the text's size.
/// The room the home screen has for what scrolls, above its pinned buttons and inside its margins,
/// which says whether the column closes up to fit: the gaps between its sections and the height of
/// the day's line, never the text or a button.
struct HomeRoom: Equatable {
    /// The height, in points.
    let height: CGFloat
    /// Whether the screen is a short one, such as an iPhone SE's, on which the fullest screen fits
    /// only closed up. Never at the accessibility text sizes, where the screen scrolls whatever its gaps.
    let isShort: Bool

    /// The least height that holds the fullest screen at the default text size with its gaps open.
    static let shortest: CGFloat = 480

    /// The room of `height` points at `textSize`.
    init(height: CGFloat, textSize: DynamicTypeSize) {
        self.height = height
        isShort = height < Self.shortest && !textSize.isAccessibilitySize
    }
}
