import SwiftUI

// A Layout rather than an HStack of flexible frames: an HStack shares its width by what each child
// can take, so a long line in one card widened it and the cards' edges no longer met anything above.
// Rejected: Grid, whose columns are as wide as their widest cell, the same problem.
/// Subviews side by side, each the same width with one gutter between them and each as tall as the
/// tallest, so cards in the row share their top and bottom edges. A subview with nothing to show is
/// left out, and the rest share the width.
struct EqualWidthRow: Layout {
    /// The gap between two subviews.
    let gutter: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let showing = showing(subviews)
        let width = proposal.width ?? showing.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +)
        return CGSize(width: width, height: height(of: showing, column: column(in: width, count: showing.count)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let showing = showing(subviews)
        let column = column(in: bounds.width, count: showing.count)
        let height = height(of: showing, column: column)
        for (index, subview) in showing.enumerated() {
            let leading = bounds.minX + CGFloat(index) * (column + gutter)
            subview.place(at: CGPoint(x: leading, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: column, height: height))
        }
    }
}

extension EqualWidthRow {
    fileprivate func showing(_ subviews: Subviews) -> [LayoutSubview] {
        subviews.filter { $0.sizeThatFits(.unspecified) != .zero }
    }

    fileprivate func column(in width: CGFloat, count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        return max((width - gutter * CGFloat(count - 1)) / CGFloat(count), 0)
    }

    fileprivate func height(of subviews: [LayoutSubview], column: CGFloat) -> CGFloat {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
    }
}
