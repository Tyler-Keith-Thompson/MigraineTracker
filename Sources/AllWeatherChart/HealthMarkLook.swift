import CoreGraphics

// Named rather than written in the chart, so the legend's samples (HealthLegend) are the marks the chart draws.
extension HealthSeries.Quantity {
    /// How strong a mark is drawn: full where it is well below the usual, or for a level with no usual to
    /// compare it with, and fainter elsewhere.
    ///
    /// - Parameters:
    ///   - isWellBelowUsual: Whether the mark stands out.
    ///   - hasUsual: Whether the series has a line of what is usual.
    ///   - isForward: Whether the series is the one brought forward.
    func markOpacity(isWellBelowUsual: Bool, hasUsual: Bool, isForward: Bool) -> Double {
        switch self {
        // See-through behind the lines, less so once it is what the person looks at.
        case .sleep: isWellBelowUsual ? 1 : isForward ? 0.6 : 0.4
        case .heartRateVariability: isWellBelowUsual || !hasUsual ? 1 : 0.5
        }
    }

    /// How thick a level of the heart rate variability is drawn, in points.
    static func levelWidth(isWellBelowUsual: Bool) -> CGFloat {
        isWellBelowUsual ? 5 : 3
    }

    /// How thick the line of what is usual is drawn, in points.
    static let usualLineWidth: CGFloat = 1
}
