import Foundation

extension [CGFloat] {
    // The least total movement (squared) that keeps the order: less each one's share of the gaps, the
    // positions only have to rise, which pooling adjacent violators finds.
    /// These positions along a line moved as little as keeps each at least `gap` from the next and all of
    /// them within `bounds`, each at the index it had. Where they don't all fit, they stand evenly across
    /// `bounds`.
    ///
    /// - Complexity: O(*n* log *n*).
    func apart(by gap: CGFloat, within bounds: ClosedRange<CGFloat>) -> [CGFloat] {
        guard count > 1 else { return map { Swift.min(Swift.max($0, bounds.lowerBound), bounds.upperBound) } }
        let gap = Swift.min(gap, (bounds.upperBound - bounds.lowerBound) / CGFloat(count - 1))
        let order = indices.sorted { (self[$0], $0) < (self[$1], $1) }
        var pools: [Pool] = []
        for (rank, index) in order.enumerated() {
            pools.append(Pool(sum: self[index] - CGFloat(rank) * gap, count: 1))
            while pools.count > 1, let last = pools.last, last.mean < pools[pools.count - 2].mean {
                pools.removeLast()
                pools[pools.count - 1].sum += last.sum
                pools[pools.count - 1].count += last.count
            }
        }
        let highest = bounds.upperBound - CGFloat(count - 1) * gap
        let spread = pools.flatMap { pool in
            repeatElement(Swift.min(Swift.max(pool.mean, bounds.lowerBound), highest), count: pool.count)
        }
        var positions = self
        for (rank, index) in order.enumerated() {
            positions[index] = spread[rank] + CGFloat(rank) * gap
        }
        return positions
    }
}

/// Neighbours moved together, by their mean.
private struct Pool {
    var sum: CGFloat
    var count: Int

    var mean: CGFloat { sum / CGFloat(count) }
}
