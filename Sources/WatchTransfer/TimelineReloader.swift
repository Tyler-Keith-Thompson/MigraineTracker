import DependencyInjection
import Mockable
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Asks the system to draw the app's widgets and complications again from a new timeline: the seam
/// over WidgetKit's `WidgetCenter`.
@Mockable
package protocol TimelineReloader: Sendable {
    /// Asks every widget and complication of the app for a new timeline.
    func reloadAllTimelines()
}

struct _TimelineReloader: TimelineReloader {
    func reloadAllTimelines() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}

extension Container {
    // Unique: the conformer holds nothing; every call goes to WidgetKit.
    /// What asks the watch's complications for a new timeline once a new report is kept.
    package static let watchTransferTimelineReloader = Factory { _TimelineReloader() as TimelineReloader }
}
