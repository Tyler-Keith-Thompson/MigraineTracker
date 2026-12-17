import SwiftUI

/// The Apple Watch app, embedded in the iPhone app: its composition root, as the iPhone app's is
/// (`Container.x.register { … }` in `init()`, before the first view resolves it).
@main
struct MigraineTrackerWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchHomeView()
        }
    }
}
