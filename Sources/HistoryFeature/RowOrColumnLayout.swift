import SwiftUI

// A Layout rather than ViewThatFits: ViewThatFits holds each arrangement's views at once, so the
// callout's buttons and words would stand twice in the view tree, for VoiceOver's rotor and for the
// view tests that read them. Rejected: an HStack that wraps its words when narrow, which broke
// "Add a migraine here" over two lines beside a button of one.
/// Its views on one line, the first at the leading edge and the rest after it, the last at the
/// trailing edge unless ``spreads`` is false, while their widths fit the width offered; otherwise one
/// over the other from the leading edge.
struct RowOrColumnLayout: Layout {
    /// The gap between two views side by side.
    let spacing: CGFloat
    /// The gap between two views one over the other: none for buttons, whose 44-point targets
    /// already part them.
    var columnSpacing: CGFloat?
    /// Whether the last view on the line stands at the trailing edge, or right after the one before it.
    var spreads = true

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let rowWidth = ideals.map(\.width).reduce(0, +) + spacing * CGFloat(max(ideals.count - 1, 0))
        guard let width = proposal.width else {
            return CGSize(width: rowWidth, height: ideals.map(\.height).max() ?? 0)
        }
        if rowWidth <= width {
            return CGSize(width: width, height: ideals.map(\.height).max() ?? 0)
        }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + (columnSpacing ?? spacing) * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let rowWidth = ideals.map(\.width).reduce(0, +) + spacing * CGFloat(max(ideals.count - 1, 0))
        if rowWidth <= bounds.width {
            let height = ideals.map(\.height).max() ?? 0
            var leading = bounds.minX
            for (index, (subview, ideal)) in zip(subviews, ideals).enumerated() {
                // The last at the trailing edge, so a pair stands at the callout's two edges.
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
            top += subview.sizeThatFits(column).height + (columnSpacing ?? spacing)
        }
    }
}
