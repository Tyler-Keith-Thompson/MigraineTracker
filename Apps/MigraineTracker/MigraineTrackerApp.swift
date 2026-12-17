import DebugDrawer
import DebugDrawerAppInfoPlugin
import DebugDrawerConsolePlugin
import DebugDrawerPerformancePlugin
import DebugDrawerUserDefaultsPlugin
import DependencyInjection
import Foundation
import HistoryBackfill
import MigraineLog
import PressureHistory
import RootFeature
import SwiftUI
import WatchTransfer

// Debug builds alone link it (BUILD.bazel), so a release binary holds none of the sample data.
#if DEBUG
    import SampleDataDrawer
#endif

/// The app: the composition root, where production registers what it swaps in for a module's
/// default (`Container.x.register { … }` in `init()`, before the first view resolves it).
@main
struct MigraineTrackerApp: App {
    // In step with BGTaskSchedulerPermittedIdentifiers in Info.plist (info_plist_test pins it): the
    // bundle identifier and ".weatherfill".
    private static let weatherFillTask = "io.github.tyler-keith-thompson.migrainetracker.weatherfill"
    @Environment(\.scenePhase) private var scenePhase
    // Lazy rather than @ConstructorInjected: the schedule resolves the fill, which resolves the
    // stores, so it must not resolve before init() registers the stores on disk. Its first read is
    // in init(), after them.
    @LazyInjected(Container.weatherFillSchedule) private var weatherFillSchedule: WeatherFillSchedule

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

        // The identifiers of the migraines received from the watch, so one deleted in History doesn't
        // come back when the watch sends it again; beside the log, protected as it is.
        Container.receivedMigraineIDs.register {
            Container.receivedMigraineIDsFile(.applicationSupportDirectory.appending(path: "ReceivedMigraineIDs"))
        }

        // What the Apple Watch sends: migraines, kept in the log registered above, each once however
        // often it arrives, with a receipt back to the watch once kept, and the watch barometer's
        // readings, kept in the history registered above, each once. Made after the stores on disk
        // are registered, as it resolves them as it is made, and started before the app finishes
        // launching, as WatchConnectivity hands over what arrived while the app wasn't running as soon
        // as the session activates. It runs for as long as the app does, so nothing cancels it.
        // Health gets each migraine when the home screen next copies the log there.
        let watchInbox = Container.watchInbox()
        Task { await watchInbox.run() }

        // The weather's newest sea-level pressure and its trend, sent to the watch now, after each fill
        // and each time the person picks a unit. It runs apart from the background refresh task, so
        // the report after a background fill leaves only if the app is still running once the fill
        // has stored; otherwise it leaves the next time the app runs. Subscribed here, before the
        // sender reads the history, so a fill that lands meanwhile isn't missed.
        let reportSender = Container.pressureReportSender()
        let storedReadings = Container.storedWeatherReadings().subscription()
        Task { await reportSender.run(after: storedReadings) }

        // The system calls a background task's handler only when it was registered before the app
        // finished launching.
        weatherFillSchedule.registerBackgroundFill(identifier: Self.weatherFillTask)

        // Debug builds only: release builds have no install calls, and DebugDrawer's own API
        // compiles to no-ops there.
        #if DEBUG
            DebugDrawer.shared.installAppInfo()
            DebugDrawer.shared.installConsole()
            DebugDrawer.shared.installPerformance()
            UserDefaultsBrowser.install()
            // Made after the stores on disk are registered above: it resolves its stores as it is
            // made, so it seeds and clears those.
            DebugDrawer.shared.registerGlobal(SampleDataPlugin())
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .debugDrawer()
                .debugDrawerTrigger()
                // While the app is in front, the history fills from the weather source at once and
                // every 15 minutes (the first time, 90 days back); leaving it cancels the fills and
                // asks for a background refresh instead.
                .task(id: scenePhase) {
                    switch scenePhase {
                    case .active:
                        await weatherFillSchedule.fillWhileActive()
                    case .background:
                        weatherFillSchedule.scheduleBackgroundFill(identifier: Self.weatherFillTask)
                    default:
                        return
                    }
                }
        }
    }
}
