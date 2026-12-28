import CalloutPlacementModule
import DesignSystem
import SwiftUI

extension View {
    /// Draws `callout` over this chart's plot, whose frame it reports through ``ChartPlotKey``, on the
    /// half away from `selected`, changing no layout around the chart.
    ///
    /// Goes after the chart's own accessibility where that ignores its children, so the callout's buttons
    /// are elements of their own.
    ///
    /// - Parameters:
    ///   - callout: What stands over the plot, or nil for nothing.
    ///   - domain: The times the plot spans.
    ///   - selected: The start of the moment selected, or nil while none is.
    ///   - isOverlaid: Whether the plot is the one with every series over each other: beside the rule the
    ///     callout then starts at the plot's top and never reaches the rule.
    func calloutOverPlot(_ callout: ChartCallout?, domain: ClosedRange<Date>, selected: Date?, isOverlaid: Bool = false) -> some View {
        modifier(ChartCalloutOverlay(callout: callout, domain: domain, selected: selected, isOverlaid: isOverlaid))
    }
}

private struct ChartCalloutOverlay: ViewModifier {
    let callout: ChartCallout?
    let domain: ClosedRange<Date>
    let selected: Date?
    let isOverlaid: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // Between the callout and the rule beside it, and the plot's top over it.
    @ScaledSpacing(.betweenItems) private var gap
    // Wide enough for a moment's hours with its day, and the two actions, on a line each at the
    // default size. A plot under 480 points (every iPhone held upright), whose 0.6 is narrower, gets
    // the compact callout, which leaves out what the header shows.
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 288

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(ChartPlotKey.self, alignment: .topLeading) { frame in
            if let callout {
                let spansChart = dynamicTypeSize.isAccessibilitySize
                let plot = frame.map { ChartPlot(frame: $0, domain: domain, selected: selected) }
                CalloutLayout(
                    plot: plot, gap: isOverlaid && !spansChart ? 0 : gap, maxWidth: plot.map { maxWidth(of: callout, over: $0) } ?? width,
                    spansChart: spansChart
                ) {
                    callout.compact(plot.map { CalloutPlacement.isCompact(plotWidth: $0.frame.width, maxWidth: width) } == true)
                }
            }
        }
    }

    /// The widest `callout` is over `plot`.
    private func maxWidth(of callout: ChartCallout, over plot: ChartPlot) -> CGFloat {
        guard isOverlaid else { return width }
        let room = switch callout {
        case .moment: plot.roomBesideAnyRule
        case .added: plot.roomBesideRule
        }
        return min(width, max(room - gap, 0))
    }
}

extension ChartPlot {
    // Half the plot for a moment's callout wherever the moment is, so its words don't wrap anew under a
    // moving finger.
    /// The width on the wider side of the moment's rule wherever it stands: half the plot.
    var roomBesideAnyRule: CGFloat {
        frame.width / 2
    }

    // A migraine added stays where it is, so its callout, with more to say, takes all the room there is.
    /// The width on the wider side of the moment's rule where it stands.
    var roomBesideRule: CGFloat {
        selection.map { max($0 - frame.minX, frame.maxX - $0) } ?? roomBesideAnyRule
    }
}
