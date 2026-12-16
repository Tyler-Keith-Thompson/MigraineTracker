import SwiftUI

/// A horizontal stack that gives each of its views the same width, and all of them the height of
/// the tallest.
///
/// Its ideal width is its widest view's ideal width once per view, plus the spacing, so inside a
/// `ViewThatFits` it fits only where every view fits at that width. Given a width, it fills it.
struct EqualWidthHStack: Layout {
    /// The gap between neighbouring views.
    var spacing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? idealWidth(of: subviews)
        let cell = cellWidth(in: width, for: subviews)
        let height = subviews
            .map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }
            .max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cell = cellWidth(in: bounds.width, for: subviews)
        let placement = ProposedViewSize(width: cell, height: bounds.height)
        for (index, subview) in subviews.enumerated() {
            let leading = bounds.minX + CGFloat(index) * (cell + spacing)
            subview.place(at: CGPoint(x: leading, y: bounds.minY), anchor: .topLeading, proposal: placement)
        }
    }

    /// The width every view fits in at its ideal size, once per view, plus the spacing.
    private func idealWidth(of subviews: Subviews) -> CGFloat {
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return widest * CGFloat(subviews.count) + totalSpacing(for: subviews)
    }

    /// Each view's width when the stack is `width` wide.
    private func cellWidth(in width: CGFloat, for subviews: Subviews) -> CGFloat {
        guard !subviews.isEmpty else { return 0 }
        return max(0, (width - totalSpacing(for: subviews)) / CGFloat(subviews.count))
    }

    private func totalSpacing(for subviews: Subviews) -> CGFloat {
        spacing * CGFloat(max(0, subviews.count - 1))
    }
}
