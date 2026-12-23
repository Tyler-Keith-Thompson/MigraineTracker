import SwiftUI

// Where the screen is tall enough the curve goes under the reading, across the width; where it isn't
// (a large iPhone held sideways), under the reading it would have less than its least height and
// run on under the pinned buttons, so there the reading takes the leading third and the curve the
// rest, as tall as the whole room above the buttons, and what follows scrolls into view under both.
// Decided here rather than by the size class alone, since only a layout learns how tall the reading
// is at the width it is given, which the text size and the trend's words change.
// Rejected: a smaller curve under the reading (its turns too close to read), and the cards beside
// the curve (three columns, each too narrow for its words).
/// The reading over the day's curve, the curve as tall as the room leaves and never under its least
/// height, or, where that doesn't fit or `prefersSideBySide`, unless `allowsSideBySide` is false, the reading in the leading third and the
/// curve beside it, the whole room tall. With one subview, the reading alone, as tall as it is.
struct ReadingAndCurveLayout: Layout {
    /// The gap between the reading and the curve under it.
    let spacing: CGFloat
    /// The gap between the reading and the curve beside it.
    let gutter: CGFloat
    /// The height the screen shows above its pinned buttons, inside its margins.
    let room: CGFloat
    /// The curve's least height, its words included.
    let leastCurveHeight: CGFloat
    /// Whether the reading goes beside the curve whatever the room, as in a compact height.
    let prefersSideBySide: Bool
    /// Whether the reading may go beside the curve at all; not at the accessibility text sizes, where
    /// a third of the width breaks the figure and its unit apart, and the curve scrolls under it.
    let allowsSideBySide: Bool

    /// How the reading and the curve are placed.
    private enum Arrangement {
        /// The reading over the curve, the reading this tall.
        case stacked(readingHeight: CGFloat)
        /// The reading beside the curve, its column this wide.
        case sideBySide(readingWidth: CGFloat)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? room
        guard let reading = subviews.first else { return .zero }
        guard subviews.count > 1 else {
            return CGSize(width: width, height: reading.sizeThatFits(ProposedViewSize(width: width, height: nil)).height)
        }
        let offered = proposal.height ?? 0
        switch arrangement(of: reading, width: width) {
        case .stacked(let readingHeight):
            return CGSize(width: width, height: max(offered, readingHeight + spacing + leastCurveHeight))
        case .sideBySide(let readingWidth):
            let readingHeight = reading.sizeThatFits(ProposedViewSize(width: readingWidth, height: nil)).height
            return CGSize(width: width, height: max(offered, room, readingHeight, leastCurveHeight))
        }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let reading = subviews.first else { return }
        guard subviews.count > 1, let curve = subviews.last else {
            reading.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
            return
        }
        switch arrangement(of: reading, width: bounds.width) {
        case .stacked(let readingHeight):
            reading.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
            let top = readingHeight + spacing
            curve.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + top),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: max(bounds.height - top, 0))
            )
        case .sideBySide(let readingWidth):
            reading.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: readingWidth, height: nil))
            curve.place(
                at: CGPoint(x: bounds.minX + readingWidth + gutter, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: max(bounds.width - readingWidth - gutter, 0), height: bounds.height)
            )
        }
    }

    private func arrangement(of reading: LayoutSubview, width: CGFloat) -> Arrangement {
        let readingHeight = reading.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        guard allowsSideBySide, prefersSideBySide || room - readingHeight - spacing < leastCurveHeight else {
            return .stacked(readingHeight: readingHeight)
        }
        return .sideBySide(readingWidth: (width - gutter) / 3)
    }
}
