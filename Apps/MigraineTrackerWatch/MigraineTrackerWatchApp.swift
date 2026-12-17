import DependencyInjection
import MigraineLog
import SwiftUI
import WatchHomeFeature
import WatchTransfer

/// The Apple Watch app, embedded in the iPhone app: its composition root, as the iPhone app's is
/// (`Container.x.register { … }` in `init()`, before the first view resolves it).
@main
struct MigraineTrackerWatchApp: App {
    init() {
        // The watch's own migraine log, where a migraine waits until the iPhone has it: sealed as the
        // iPhone's is, in the watch's Application Support, which the system never clears. Runs before
        // anything resolves the store, so keep it out of this struct's injected properties.
        Container.migraineLogStore.register {
            Container.migraineLogFileStore(.applicationSupportDirectory.appending(path: "MigraineLog.store"))
        }

        // Made after the store on disk is registered: the sender resolves it as it is made. It runs
        // for as long as the app does, so nothing cancels it; it activates the session, sends what
        // the last launch didn't or the iPhone hasn't confirmed, sends again what fails, and empties
        // the watch's log as the iPhone's receipt for each migraine arrives.
        let sender = Container.migraineSender()
        Task { await sender.run() }

        // The newest pressure report the iPhone sent, which the screen shows each time it appears.
        // Started before the session activates (the sender above activates it), as WatchConnectivity
        // hands over the context waiting for the watch as soon as it does. It runs for as long as the
        // app does, so nothing cancels it.
        let reports = Container.pressureReportReceiver()
        Task { await reports.run() }
    }

    var body: some Scene {
        WindowGroup {
            WatchHomeView()
        }
    }
}
