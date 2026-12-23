import Events
import SwiftUI
import SwiftUITracking
import Trackers
import UsageAnalytics

// A workaround for Traffluent 0.0.130's trackScreen(_:) (MT-112), to remove once Traffluent fixes
// it. On iOS that modifier holds each appearance until a UIView it places behind the screen is told
// it moved to its window. A view RootView swaps in (a tab the bar picks, the home screen after the
// onboarding) appears, but that UIView is never told, so its ScreenViewed is never tracked: only
// the screen shown at launch was. RootView's screens are never pushed, and the app sets its tracker
// in the SwiftUI environment around RootView, so they need neither of the waits that modifier
// makes (for the window's tracker, or for one other than Tracker.noOp). Everything else
// trackScreen(_:) does is kept: the screen's name on every event tracked inside it, and one
// ScreenViewed an appearance, tracked as SwiftUI's onAppear runs. Rejected: trackScreen(_:) beside
// an onAppear of our own (two views of a screen once Traffluent tracks it again), a TabView (a
// redesign of the bar, which keeps each screen alive rather than starting it afresh).
extension View {
    /// The view, tracked as the screen named `screen`: one `ScreenViewed` each time it appears, and
    /// every event tracked through the environment's tracker inside it carrying `screen` as its
    /// `ScreenKey`.
    ///
    /// - Parameter screen: The screen's name.
    /// - Returns: The view, tracked as that screen.
    func trackScreenOnAppear(_ screen: ScreenName) -> some View {
        modifier(TrackScreenOnAppear(screen: screen.rawValue))
    }
}

/// Puts the environment's tracker, enriched with its screen, in its content's environment, and
/// tracks the screen's view through it each time the content appears.
private struct TrackScreenOnAppear: ViewModifier {
    let screen: String
    @Environment(\.tracker) private var tracker

    func body(content: Content) -> some View {
        let screenTracker = tracker.enriched(by: Enricher { [screen] context in
            context[ScreenKey.self] = screen
        })
        content
            .environment(\.tracker, screenTracker)
            .onAppear { [screen] in
                screenTracker.track(ScreenViewed(screen: screen))
            }
    }
}
