import SwiftUI

// A Layout rather than ViewThatFits: ViewThatFits holds each arrangement's views at once, so a
// row's buttons and words would stand twice in the view tree, for VoiceOver's rotor and for the
// view tests that read them. Rejected: an HStack that wraps its words when narrow, which broke
// "Add a migraine here" over two lines beside a button of one.
/// A layout that puts its views on one line while their widths fit the width offered, and otherwise
/// one over the other from the leading edge.
///
/// On one line, the first view stands at the leading edge, and the last at the trailing edge or right
/// after the one before it. Use it for buttons side by side that can't wrap, so they never widen the
/// screen at a large text size.
public struct RowOrColumnLayout: Layout {
    private let spacing: CGFloat
    private let columnSpacing: CGFloat
    private let spreads: Bool

    /// A line of views, or a column of them where the line doesn't fit.
    ///
    /// - Parameters:
    ///   - spacing: The least gap between two views side by side.
    ///   - columnSpacing: The gap between two views one over the other, `spacing` when `nil`; none suits
    ///     buttons without an outline, whose 44-point targets already part them.
    ///   - spreads: Whether the last view on the line stands at the trailing edge, or right after the
    ///     one before it.
    public init(spacing: CGFloat, columnSpacing: CGFloat? = nil, spreads: Bool = true) {
        self.spacing = spacing
        self.columnSpacing = columnSpacing ?? spacing
        self.spreads = spreads
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let rowWidth = ideals.map(\.width).reduce(0, +) + spacing * CGFloat(max(ideals.count - 1, 0))
        guard let width = proposal.width else {
            return CGSize(width: rowWidth, height: ideals.map(\.height).max() ?? 0)
        }
        if rowWidth <= width {
            return CGSize(width: width, height: ideals.map(\.height).max() ?? 0)
        }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + columnSpacing * CGFloat(max(heights.count - 1, 0)))
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let rowWidth = ideals.map(\.width).reduce(0, +) + spacing * CGFloat(max(ideals.count - 1, 0))
        if rowWidth <= bounds.width {
            let height = ideals.map(\.height).max() ?? 0
            var leading = bounds.minX
            for (index, (subview, ideal)) in zip(subviews, ideals).enumerated() {
                // The last at the trailing edge, so a pair stands at the line's two edges.
                let isLast = spreads && index == subviews.count - 1 && subviews.count > 1
                let origin = isLast ? bounds.maxX - ideal.width : leading
                subview.place(
                    at: CGPoint(x: origin, y: bounds.minY + (height - ideal.height) / 2),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(ideal)
                )
                leading += ideal.width + spacing
            }
            return
        }
        var top = bounds.minY
        let column = ProposedViewSize(width: bounds.width, height: nil)
        for subview in subviews {
            subview.place(at: CGPoint(x: bounds.minX, y: top), anchor: .topLeading, proposal: column)
            top += subview.sizeThatFits(column).height + columnSpacing
        }
    }
}
