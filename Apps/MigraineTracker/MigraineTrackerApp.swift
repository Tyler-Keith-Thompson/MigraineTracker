import DebugDrawer
import DebugDrawerAppInfoPlugin
import DebugDrawerConsolePlugin
import DebugDrawerPerformancePlugin
import DebugDrawerUserDefaultsPlugin
import DependencyInjection
import Foundation
import GreetingFeature
import PressureHistory
import SwiftUI

/// The app: the composition root, where production registers what it swaps in for a module's
/// default (`Container.x.register { … }` in `init()`, before the first view resolves it).
@main
struct MigraineTrackerApp: App {
    init() {
        // The history outlives the app: kept in Application Support, which the person's backups
        // include and the system never clears, unlike Caches.
        // Runs before anything resolves the store, so keep it out of this struct's injected properties: they initialize first.
        Container.pressureHistoryStore.register {
            Container.pressureHistoryFileStore(.applicationSupportDirectory.appending(path: "PressureHistory.store"))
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
            GreetingView()
                .debugDrawer()
                .debugDrawerTrigger()
        }
    }
}
