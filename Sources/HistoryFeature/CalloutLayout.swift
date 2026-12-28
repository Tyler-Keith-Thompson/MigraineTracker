import CalloutPlacementModule
import Charts
import SwiftUI

// A Layout rather than an offset read from a measured width: the callout's place depends on which
// half the rule is in, and its height on its width, which a Layout settles in one pass with no state.
// The callout takes the whole width it is proposed, so its place at the trailing edge never depends
// on how long its words are.
// Across the whole chart at the accessibility sizes, axis labels and all, rather than beside the
// rule or across the plot alone: their axis labels leave a plot too narrow for words that large,
// which broke a time over a letter a line. It may then reach below the chart, over what follows,
// which × uncovers. Rejected: a sheet (it covers the chart the moment is on) and the callout in the
// screen's column there (the layout jumping as the finger lifts, the very thing the callout ends).
// Beside the rule, the gap gives way before the plot's bottom does: the date labels sit just under
// the plot, how close depending on the system's Swift Charts (iOS 27 draws them about 4 points
// higher than iOS 26), so a callout reaching past the plot's bottom covers them. Rejected: an
// offset on the axis labels, which would move them on every chart to clear one overlay.
/// Lays the moment's callout over a chart: at the top of its plot, `gap` under its top, or less where
/// that would carry its bottom below the plot's, so it never covers the date labels under it, flush
/// with the edge `CalloutPlacement` picks and as wide as it says, so it keeps one width and place
/// while the rule moves within a half; or across the chart's whole width when it spans, `gap` under
/// the plot's top. It takes the whole space it is offered, as an overlay over the chart, and changes
/// nothing around it; a callout of a migraine added that reaches past what follows the chart has room
/// made for it by `roomUnderAddedCallout(spacing:)`.
struct CalloutLayout: Layout {
    /// The chart's plot and its rule, as Swift Charts last laid them out, or nil before it has.
    let plot: ChartPlot?
    /// The space between the plot's top and the callout.
    let gap: CGFloat
    /// The widest the callout is beside the rule.
    let maxWidth: CGFloat
    /// Whether the callout spans the chart's whole width, at the accessibility text sizes.
    let spansChart: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let callout = subviews.first else { return }
        let frame = plot?.frame ?? CGRect(origin: .zero, size: bounds.size)
        let placement = spansChart
            ? CalloutPlacement.spanning(0 ... bounds.width)
            : CalloutPlacement(selection: plot?.selection, plot: frame.minX ... frame.maxX, maxWidth: maxWidth)
        let calloutProposal = ProposedViewSize(width: placement.width, height: nil)
        let room = frame.height - callout.sizeThatFits(calloutProposal).height
        let top = spansChart ? gap : min(gap, max(room, 0))
        callout.place(
            at: CGPoint(x: bounds.minX + placement.leadingEdge, y: bounds.minY + frame.minY + top),
            anchor: .topLeading,
            proposal: calloutProposal
        )
    }
}

/// Where a chart's plot stands within the chart, and where the rule of the moment selected stands
/// across it, both in the chart's own coordinates.
struct ChartPlot: Equatable {
    /// The plot's frame.
    let frame: CGRect
    /// The x of the moment's rule, or nil while none is selected or it is off the chart.
    let selection: CGFloat?

    /// The plot `proxy` lays out within `geometry`, the chart's whole frame, with the rule at
    /// `selected`.
    @MainActor
    init(proxy: ChartProxy, geometry: GeometryProxy, selected: Date?) {
        let frame = proxy.plotFrame.map { geometry[$0] } ?? CGRect(origin: .zero, size: geometry.size)
        self.frame = frame
        selection = selected.flatMap { proxy.position(forX: $0) }.map { frame.minX + $0 }
    }
}

/// Carries a chart's plot from its background, where Swift Charts gives the proxy, up to the
/// overlay that places the callout.
struct ChartPlotKey: PreferenceKey {
    static let defaultValue: ChartPlot? = nil

    static func reduce(value: inout ChartPlot?, nextValue: () -> ChartPlot?) {
        value = nextValue() ?? value
    }
}
