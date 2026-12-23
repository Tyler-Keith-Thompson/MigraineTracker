import SwiftUI

// A Layout rather than a VStack with a flexible frame: inside a ScrollView a VStack is offered no
// height to share, so a frame of infinite height takes only what its content asks. Here the column
// is told the height it has, and the one subview marked to fill it takes what the others leave.
// Rejected: a GeometryReader measuring each section and setting the curve's height in state, a
// second layout pass on each change that would flicker as the risk arrives.
/// A column of subviews from the top, leading, with one gap between each two that show, in which
/// the subview marked with `fillsColumn(minimum:)` is offered what the others leave of `height`, and
/// never less than its minimum, so the column scrolls rather than squeezing it, and takes the
/// height it answers with.
struct FillingColumn: Layout {
    /// The gap between two subviews that show.
    let spacing: CGFloat
    /// The height the column fills.
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let heights = heights(of: subviews, width: width)
        return CGSize(width: width, height: total(of: heights))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var top = bounds.minY
        for (subview, height) in zip(subviews, heights(of: subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX, y: top), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: height))
            if height > 0 {
                top += height + spacing
            }
        }
    }
}

extension FillingColumn {
    // A subview with nothing to show, such as a panel that is closed, is 0 tall and takes no gap.
    fileprivate func heights(of subviews: Subviews, width: CGFloat) -> [CGFloat] {
        let fixed = subviews.map { subview in
            subview[ColumnFill.self] == nil ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height : 0
        }
        let showing = zip(subviews, fixed).filter { $0[ColumnFill.self] != nil || $1 > 0 }.count
        let left = height - fixed.reduce(0, +) - spacing * CGFloat(max(showing - 1, 0))
        // The filling subview is offered what is left and may answer taller, as one laid out by
        // its own rules does (ReadingAndCurveLayout).
        return zip(subviews, fixed).map { subview, height in
            subview[ColumnFill.self].map { minimum in
                subview.sizeThatFits(ProposedViewSize(width: width, height: max(minimum, left))).height
            } ?? height
        }
    }

    fileprivate func total(of heights: [CGFloat]) -> CGFloat {
        let showing = heights.filter { $0 > 0 }
        return showing.reduce(0, +) + spacing * CGFloat(max(showing.count - 1, 0))
    }
}

/// The least height of the subview that fills a `FillingColumn`, or `nil` for every other one.
private struct ColumnFill: LayoutValueKey {
    static let defaultValue: CGFloat? = nil
}

extension View {
    /// Marks the view as the one that fills a `FillingColumn`'s height, never shorter than `minimum`.
    func fillsColumn(minimum: CGFloat) -> some View {
        layoutValue(key: ColumnFill.self, value: minimum)
    }
}
