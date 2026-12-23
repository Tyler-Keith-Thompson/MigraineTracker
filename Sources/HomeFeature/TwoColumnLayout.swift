import SwiftUI

// A Layout rather than an HStack of two flexible frames: an HStack shares its width by what each
// child can take, so a long line in the risk's column moved the column line, and nothing under the
// columns could meet it. Here each column is exactly half the width less the gutter, whatever it
// holds. Rejected: Grid, whose columns are as wide as their widest cell, the same problem.
/// Two columns of the same width with one gutter between them: the first subview in the leading
/// column, every other one stacked in the trailing column, each column from the top.
struct TwoColumnLayout: Layout {
    /// The gap between the two columns.
    let gutter: CGFloat
    /// The gap between the views stacked in the trailing column.
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? idealWidth(of: subviews)
        let column = columnWidth(in: width)
        let leading = subviews.first.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height } ?? 0
        let trailing = trailingHeights(of: subviews, column: column)
        let trailingHeight = trailing.reduce(0, +) + spacing * CGFloat(max(trailing.count - 1, 0))
        return CGSize(width: width, height: max(leading, trailingHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = columnWidth(in: bounds.width)
        let columnProposal = ProposedViewSize(width: column, height: nil)
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: columnProposal)
        var top = bounds.minY
        for (subview, height) in zip(subviews.dropFirst(), trailingHeights(of: subviews, column: column)) {
            subview.place(at: CGPoint(x: bounds.minX + column + gutter, y: top), anchor: .topLeading, proposal: columnProposal)
            top += height + spacing
        }
    }
}

extension TwoColumnLayout {
    fileprivate func columnWidth(in width: CGFloat) -> CGFloat {
        max((width - gutter) / 2, 0)
    }

    fileprivate func trailingHeights(of subviews: Subviews, column: CGFloat) -> [CGFloat] {
        subviews.dropFirst().map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }
    }

    // Wide enough that the wider column's ideal fits in both.
    fileprivate func idealWidth(of subviews: Subviews) -> CGFloat {
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return widest * 2 + gutter
    }
}
