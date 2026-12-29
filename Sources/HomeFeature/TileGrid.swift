import SwiftUI

// By the width it gets rather than by the device, as the narrowest iPad window and an iPhone with a larger
// display zoom are 320 points wide. Rejected: ViewThatFits over a grid for each count, which builds every
// tile twice; and LazyVGrid's adaptive columns, which would leave the seventh tile alone in a row.
/// Subviews in rows of tiles of one width, as many to a row as the first of `columns` that gives each its
/// least width. The tiles of a row are as tall as its tallest, and a short last row's stand under those over them.
struct TileGrid: Layout {
    /// How many tiles a row may hold, the most first; the last is used where none gives the least width.
    let columns: [Int]
    /// The least width of a tile.
    let minimumWidth: CGFloat
    /// The gap between two tiles, and between two rows.
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let most = CGFloat(columns.first ?? 1)
        let width = proposal.width ?? most * minimumWidth + (most - 1) * spacing
        let heights = rows(of: subviews, in: width).map { height(of: $0, tile: tileWidth(in: width)) }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let tile = tileWidth(in: bounds.width)
        var top = bounds.minY
        for row in rows(of: subviews, in: bounds.width) {
            let height = height(of: row, tile: tile)
            for (column, subview) in row.enumerated() {
                let leading = bounds.minX + CGFloat(column) * (tile + spacing)
                subview.place(at: CGPoint(x: leading, y: top), anchor: .topLeading, proposal: ProposedViewSize(width: tile, height: height))
            }
            top += height + spacing
        }
    }
}

extension TileGrid {
    /// How many tiles a row of `width` holds.
    fileprivate func count(in width: CGFloat) -> Int {
        max(columns.first { tileWidth(in: width, count: max($0, 1)) >= minimumWidth } ?? columns.last ?? 1, 1)
    }

    fileprivate func tileWidth(in width: CGFloat) -> CGFloat {
        tileWidth(in: width, count: count(in: width))
    }

    fileprivate func tileWidth(in width: CGFloat, count: Int) -> CGFloat {
        max((width - spacing * CGFloat(count - 1)) / CGFloat(count), 0)
    }

    fileprivate func rows(of subviews: Subviews, in width: CGFloat) -> [Subviews.SubSequence] {
        let count = count(in: width)
        return stride(from: 0, to: subviews.count, by: count).map { subviews[$0 ..< min($0 + count, subviews.count)] }
    }

    fileprivate func height(of row: Subviews.SubSequence, tile: CGFloat) -> CGFloat {
        row.map { $0.sizeThatFits(ProposedViewSize(width: tile, height: nil)).height }.max() ?? 0
    }
}
