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
        // What was logged lately, which the app keeps there too for the log button.
        Container.recentLogStore.register { Container.recentLogKeychainStore() }
    }

    var body: some Widget {
        PressureWidget()
        // Before watchOS 27 a widget's button can't have its intent run in the app, which alone can log.
        if #available(watchOS 27.0, *) {
            LogPainWidget()
        }
    }
}
