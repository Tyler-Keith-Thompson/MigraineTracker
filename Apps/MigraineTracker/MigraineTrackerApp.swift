import DebugDrawer
import DebugDrawerAppInfoPlugin
import DebugDrawerConsolePlugin
import DebugDrawerPerformancePlugin
import DebugDrawerUserDefaultsPlugin
import DependencyInjection
import Foundation
import MigraineLog
import PressureHistory
import RootFeature
import SwiftUI

/// The app: the composition root, where production registers what it swaps in for a module's
/// default (`Container.x.register { … }` in `init()`, before the first view resolves it).
@main
struct MigraineTrackerApp: App {
    init() {
        // The history and the migraine log outlive the app: kept in Application Support, which the
        // system never clears, unlike Caches. Each store leaves its own files out of backups.
        // Runs before anything resolves the stores, so keep them out of this struct's injected
        // properties: they initialize first.
        Container.pressureHistoryStore.register {
            Container.pressureHistoryFileStore(.applicationSupportDirectory.appending(path: "PressureHistory.store"))
        }
        // Beside it, sealed under the same data key.
        Container.migraineLogStore.register {
            Container.migraineLogFileStore(.applicationSupportDirectory.appending(path: "MigraineLog.store"))
        }

        // Debug builds only: release builds have no install calls, and DebugDrawer's own API
        // compiles to no-ops there.
        #if DEBUG
            DebugDrawer.shared.installAppInfo()
            DebugDrawer.shared.installConsole()
            DebugDrawer.shared.installPerformance()
            UserDefaultsBrowser.install()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .debugDrawer()
                .debugDrawerTrigger()
        }
    }
}
