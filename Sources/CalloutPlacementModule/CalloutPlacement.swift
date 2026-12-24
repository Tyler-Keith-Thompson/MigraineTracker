// Foundation rather than CoreGraphics: it gives CGFloat on every platform the Mac's tests and Linux
// build for.
import Foundation

// At the far edge of the plot rather than beside the rule: the finger scrubbing stands on the rule,
// and a callout beside it would sit under the hand on one side or the other; the side away from the
// moment is where the hand isn't. One width for the plot, whichever side and wherever the rule, so
// the callout keeps its size and place while the finger moves within a half, its words never
// reflow, and it only moves when the moment crosses the middle.
// Up to 0.6 of the plot rather than half less a gap: half a phone's plot is about 165 points, which
// wrapped a moment's time over three lines and "Add a migraine here" over two. Wider than half, a
// rule near the middle stands under the callout's inner edge; it is already as far from the rule as
// the plot allows, flush with the far edge, so it covers the rule only within that central band.
// Rejected: Swift Charts' annotation on the selection's RuleMark with overflowResolution fit to the
// chart, which centers the annotation on the rule and only pushes it inward at the chart's edges, so
// in the middle of the plot it stands right over the finger; a width up to the rule, which changed
// with every move of the finger and flipped the callout's rows to columns and back; and half the
// plot less a gap, too narrow on a phone.
/// Where the callout of the moment selected stands over a chart's plot: flush with the edge of the
/// half the moment isn't in, as wide as `maxWidth` or ``plotShare`` of the plot, whichever is less,
/// so it stays clear of the rule wherever the rule stands farther than that width from the far edge.
///
/// ```swift
/// let placement = CalloutPlacement(selection: 300, plot: 0 ... 350, maxWidth: 288)
/// placement.side          // .leading: the moment is in the trailing half
/// placement.width         // 210
/// placement.leadingEdge   // 0
/// ```
public struct CalloutPlacement: Equatable, Sendable {
    /// The edge of the plot a callout stands at.
    public enum Side: Equatable, Sendable {
        /// The plot's leading edge, for a moment in its trailing half.
        case leading
        /// The plot's trailing edge, for a moment in its leading half.
        case trailing
    }

    /// The most of the plot's width a callout beside the rule takes.
    public static let plotShare: CGFloat = 0.6

    /// The edge of the plot the callout stands at.
    public let side: Side
    /// The callout's width: `maxWidth` or ``plotShare`` of the plot's width, whichever is less, the
    /// same on either side and wherever the moment is; or the plot's width when it spans the plot.
    /// Never negative.
    public let width: CGFloat
    /// The plot's horizontal extent.
    private let plot: ClosedRange<CGFloat>

    /// The placement beside a moment whose rule stands at `selection`.
    ///
    /// - Parameters:
    ///   - selection: Where the moment's rule stands, held to the plot; nil when it isn't known yet,
    ///     which places the callout at the leading edge.
    ///   - plot: The plot's horizontal extent, in the same coordinates as `selection`.
    ///   - maxWidth: The widest the callout is, however wide the plot.
    /// - Complexity: O(1).
    public init(selection: CGFloat?, plot: ClosedRange<CGFloat>, maxWidth: CGFloat) {
        self.plot = plot
        width = Self.width(plotWidth: plot.upperBound - plot.lowerBound, maxWidth: maxWidth)
        // The trailing half's own middle counts as trailing, so a moment exactly in the middle sends
        // the callout to the leading edge, where a page is read from.
        let middle = (plot.lowerBound + plot.upperBound) / 2
        side = selection.map { min(max($0, plot.lowerBound), plot.upperBound) >= middle ? .leading : .trailing } ?? .leading
    }

    private init(side: Side, width: CGFloat, plot: ClosedRange<CGFloat>) {
        self.side = side
        self.width = width
        self.plot = plot
    }

    /// A callout across the whole plot from its leading edge, wherever the moment is: at the
    /// accessibility text sizes, where words that large leave no room beside the rule.
    ///
    /// - Parameter plot: The plot's horizontal extent.
    /// - Returns: The leading side, the plot's width as the width.
    public static func spanning(_ plot: ClosedRange<CGFloat>) -> CalloutPlacement {
        CalloutPlacement(side: .leading, width: plot.upperBound - plot.lowerBound, plot: plot)
    }

    // The callout's own rule for what it shows rather than a size class: an iPad in Split View and an
    // iPhone held sideways each get the full callout exactly when it has the room it was laid out for.
    /// Whether a callout beside the rule over a plot `plotWidth` wide is narrower than `maxWidth`, so
    /// it leaves out what the chart's header shows: the moment's time and the chart's value there.
    ///
    /// - Parameters:
    ///   - plotWidth: The plot's width.
    ///   - maxWidth: The widest the callout is, the width its full content is laid out for.
    /// - Returns: True when ``plotShare`` of the plot is narrower than `maxWidth`.
    public static func isCompact(plotWidth: CGFloat, maxWidth: CGFloat) -> Bool {
        width(plotWidth: plotWidth, maxWidth: maxWidth) < maxWidth
    }

    /// The x of the callout's leading edge: the plot's leading edge, or for the trailing side,
    /// ``width`` short of the plot's trailing edge.
    public var leadingEdge: CGFloat {
        switch side {
        case .leading: plot.lowerBound
        case .trailing: plot.upperBound - width
        }
    }

    /// `maxWidth` or ``plotShare`` of `plotWidth`, whichever is less, never negative.
    private static func width(plotWidth: CGFloat, maxWidth: CGFloat) -> CGFloat {
        max(min(maxWidth, plotWidth * plotShare), 0)
    }
}
