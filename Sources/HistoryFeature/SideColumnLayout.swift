import SwiftUI

// A layout of its own rather than AnyLayout over the stacks: the views in the side column stand
// between the others when there is one column, so no change of a stack's axis puts them in both
// places, and two containers, one per width, would rebuild every view in them when the size class
// changes (the history screen's panel for adding a migraine would appear again and take VoiceOver's
// focus).
/// Views one over the other, from the top and the leading edge; or, given a side column's width,
/// those marked `inSideColumn()` one over the other in a column of that width at the
/// trailing edge, and the rest in a column taking the width left, both from the top.
///
/// Each column is laid out as a leading `VStack` with the layout's spacing; the side column's views
/// stand at the middle of its width, as wide as the widest of them.
struct SideColumnLayout: Layout {
    /// The side column's width, or nil for one column.
    let sideColumnWidth: CGFloat?
    /// The gap between views one over the other, and between the two columns.
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        guard let sideColumnWidth else {
            return column(subviews.map { $0 }, width: proposal.width).size
        }
        let columns = Columns(subviews)
        let main = column(columns.main, width: mainColumnWidth(proposal.width, sideColumnWidth: sideColumnWidth))
        let side = column(columns.side, width: sideColumnWidth)
        return CGSize(
            width: proposal.width ?? main.size.width + spacing + sideColumnWidth,
            height: max(main.size.height, side.size.height)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        guard let sideColumnWidth else {
            place(column(subviews.map { $0 }, width: proposal.width), at: bounds.origin)
            return
        }
        let columns = Columns(subviews)
        let mainWidth = max(0, bounds.width - spacing - sideColumnWidth)
        place(column(columns.main, width: mainWidth), at: bounds.origin)
        let side = column(columns.side, width: sideColumnWidth)
        let sideX = bounds.minX + mainWidth + spacing + (sideColumnWidth - side.size.width) / 2
        place(side, at: CGPoint(x: sideX, y: bounds.minY))
    }

    /// The main column's width when the layout is offered `width`, or nil when it isn't offered one.
    private func mainColumnWidth(_ width: CGFloat?, sideColumnWidth: CGFloat) -> CGFloat? {
        width.map { max(0, $0 - spacing - sideColumnWidth) }
    }

    /// `views` one over the other, each offered `width` and its own height.
    private func column(_ views: [LayoutSubview], width: CGFloat?) -> Column {
        let proposal = ProposedViewSize(width: width, height: nil)
        let sizes = views.map { $0.sizeThatFits(proposal) }
        let height = sizes.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, views.count - 1))
        return Column(views: views, proposal: proposal, size: CGSize(width: sizes.map(\.width).max() ?? 0, height: height))
    }

    /// Places each of `column`'s views under the one before, from `origin`.
    private func place(_ column: Column, at origin: CGPoint) {
        var top = origin.y
        for view in column.views {
            let size = view.sizeThatFits(column.proposal)
            view.place(at: CGPoint(x: origin.x, y: top), anchor: .topLeading, proposal: column.proposal)
            top += size.height + spacing
        }
    }

    /// Views one over the other, the size offered to each and the size of them all.
    private struct Column {
        let views: [LayoutSubview]
        let proposal: ProposedViewSize
        let size: CGSize
    }

    /// The subviews of each column, in order.
    private struct Columns {
        let main: [LayoutSubview]
        let side: [LayoutSubview]

        init(_ subviews: Subviews) {
            main = subviews.filter { !$0[InSideColumn.self] }
            side = subviews.filter { $0[InSideColumn.self] }
        }
    }
}

/// Whether a view stands in a ``SideColumnLayout``'s side column.
private struct InSideColumn: LayoutValueKey {
    static let defaultValue = false
}

extension View {
    /// Puts this view, or each view in it, in the side column of the ``SideColumnLayout`` it is in,
    /// when the layout has one.
    func inSideColumn() -> some View {
        layoutValue(key: InSideColumn.self, value: true)
    }
}
