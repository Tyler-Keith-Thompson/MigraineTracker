import Charts
import SwiftUI

/// Where a chart's plot stands within the chart, and where the rule of the moment selected stands
/// across it, both in the chart's own coordinates.
package struct ChartPlot: Equatable {
    /// The plot's frame.
    package let frame: CGRect
    /// The x of the moment's rule, or nil while none is selected.
    package let selection: CGFloat?

    /// The plot in `frame`, spanning `domain`, with the rule at `selected`, which can stand past either edge.
    package init(frame: CGRect, domain: ClosedRange<Date>, selected: Date?) {
        self.frame = frame
        let length = domain.upperBound.timeIntervalSince(domain.lowerBound)
        selection = selected.map { selected in
            length > 0 ? frame.minX + frame.width * selected.timeIntervalSince(domain.lowerBound) / length : frame.minX
        }
    }

    /// The time at `position` across the plot, spanning `domain`: its first past the leading edge, its last past the
    /// trailing one.
    package func time(at position: CGFloat, in domain: ClosedRange<Date>) -> Date {
        guard frame.width > 0 else { return domain.lowerBound }
        let share = min(max((position - frame.minX) / frame.width, 0), 1)
        return domain.lowerBound + domain.upperBound.timeIntervalSince(domain.lowerBound) * share
    }
}

// The frame alone rather than the moment's place too, which would change the chart it is read from at
// each moment; a plot's times run evenly across it, so the frame gives every other place.
/// Carries the frame of a chart's plot, in the chart's coordinates, from its background, where Swift
/// Charts gives the proxy, up to what is drawn over the chart; nil before it is laid out.
package struct ChartPlotKey: PreferenceKey {
    package static let defaultValue: CGRect? = nil

    package static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = nextValue() ?? value
    }
}

extension View {
    /// Tells where this chart's plot stands to what is drawn over it, through ``ChartPlotKey``.
    package func reportsChartPlot() -> some View {
        chartBackground { proxy in
            GeometryReader { geometry in
                Color.clear.preference(key: ChartPlotKey.self, value: proxy.plotFrame.map { geometry[$0] })
            }
        }
    }
}
