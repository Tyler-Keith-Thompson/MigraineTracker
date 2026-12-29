import AllWeatherChart
import SwiftUI

// chartXSelection answers a drag or a finger held still, never a quick tap.
/// Selects the moment under a tap on a chart's plot, and holds it as a finger lifted from a drag does.
struct ChartTap {
    /// The chart's plot, in the chart's coordinates, or nil before it is laid out.
    let plot: CGRect?
    /// The times the plot spans.
    let domain: ClosedRange<Date>
    /// The time the selection stands at, which a tap moves, then sets to nil as the finger has lifted.
    let selection: Binding<Date?>

    /// Selects the time at `point`; nothing for one outside the plot, such as on the axis's labels.
    func select(at point: CGPoint) {
        guard let plot, plot.contains(point) else { return }
        selection.wrappedValue = ChartPlot(frame: plot, domain: domain, selected: nil).time(at: point.x, in: domain)
        selection.wrappedValue = nil
    }
}
