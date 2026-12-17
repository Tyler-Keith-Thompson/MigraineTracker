import DependencyInjection
import PressureWidgetFeature
import SwiftUI
import WatchTransfer
import WidgetKit

/// The watch app's widget extension: its composition root, as the watch app's is
/// (`Container.x.register { … }` in `init()`, before the widget resolves it).
@main
struct MigraineTrackerWatchWidget: WidgetBundle {
    init() {
        // The report the watch app keeps for the complications, in the Keychain group both share.
        Container.pressureReportStore.register { Container.pressureReportKeychainStore() }
    }

    var body: some Widget {
        PressureWidget()
    }
}
