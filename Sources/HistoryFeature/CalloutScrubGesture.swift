import AllWeatherChart
import SwiftUI
import UIKit

// The chart's own gesture never sees a touch that starts on one of the callout's buttons, so a finger
// scrubbing the forecast from there moved nothing, and lifting near the button added a migraine at the
// moment held before. UIKit's pan rather than a DragGesture, which can't fail on a vertical drag and so
// would keep the screen from scrolling.
/// Scrubs the chart under the callout with a sideways drag that starts on the callout, its buttons
/// included; the button under the finger then does nothing. A tap still reaches the button, and a drag up
/// or down the screen's scrolling.
struct CalloutScrubGesture: UIGestureRecognizerRepresentable {
    /// The chart's plot, in the coordinates of the view the gesture is on, or nil before it is laid out.
    let plot: CGRect?
    /// The times the plot spans.
    let domain: ClosedRange<Date>
    /// The time the selection stands at, which the drag moves, and sets to nil as the finger lifts.
    let selection: Binding<Date?>

    func makeUIGestureRecognizer(context: Context) -> SidewaysPanGestureRecognizer {
        SidewaysPanGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: SidewaysPanGestureRecognizer, context: Context) {
        scrub(recognizer.state, at: context.converter.localLocation.x)
    }

    /// Moves the selection by what a drag at `position` across the view did: to the time under it, or to nil as the
    /// finger lifts.
    func scrub(_ state: UIGestureRecognizer.State, at position: CGFloat) {
        switch state {
        case .began, .changed:
            guard let plot else { return }
            selection.wrappedValue = ChartPlot(frame: plot, domain: domain, selected: nil).time(at: position, in: domain)
        case .ended, .cancelled:
            selection.wrappedValue = nil
        default:
            break
        }
    }
}

/// A pan of one finger that begins only when it starts out more sideways than up or down.
final class SidewaysPanGestureRecognizer: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    init() {
        super.init(target: nil, action: nil)
        maximumNumberOfTouches = 1
        delegate = self
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        Self.isSideways(velocity(in: view))
    }

    /// Whether a drag at `velocity` goes more sideways than up or down.
    static func isSideways(_ velocity: CGPoint) -> Bool {
        abs(velocity.x) > abs(velocity.y)
    }
}
