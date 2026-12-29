import DependencyInjection
import IntentSupport
import MigraineLog
import SwiftUI
import UserNotifications
import WatchHomeFeature
import WatchTransfer

/// The Apple Watch app, embedded in the iPhone app: its composition root, as the iPhone app's is
/// (`Container.x.register { … }` in `init()`, before the first view resolves it).
@main
struct MigraineTrackerWatchApp: App {
    // Kept here, as the notification center holds its delegate weakly.
    private let riskQuestionResponder: WatchRiskQuestionResponder
    // Resolved before init()'s body runs, which registers nothing the recorder reads.
    /// The wearer's movement, recorded while the app is closed and sent by the hour as the app comes to
    /// the front.
    @ConstructorInjected(Container.movementRecorder) private var movementRecorder: MovementRecorder
    // Made in init() after the report's Keychain store is registered, which it resolves as it is made.
    private let reports: ReportDelivery
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // The watch's own migraine log, where a migraine waits until the iPhone has it: sealed as the
        // iPhone's is, in the watch's Application Support, which the system never clears. Runs before
        // anything resolves the store, so keep it out of this struct's injected properties.
        Container.migraineLogStore.register {
            Container.migraineLogFileStore(.applicationSupportDirectory.appending(path: "MigraineLog.store"))
        }

        // The report the complications show, kept in the Keychain group the widget extension shares.
        Container.pressureReportStore.register { Container.pressureReportKeychainStore() }

        // What was logged lately, kept in the same group for the Smart Stack's log button.
        Container.recentLogStore.register { Container.recentLogKeychainStore() }

        // Siri, or that button, can run an intent in a process started in the background for it, while this
        // runs. Each waits at the gate until here, so none can resolve the stores in memory.
        Container.intentGate().open()

        reports = ReportDelivery()

        // Made after the stores are registered: the sender resolves the log as it is made. It runs
        // for as long as the app does, so nothing cancels it; it activates the session, sends what
        // the last launch didn't or the iPhone hasn't confirmed, sends again what fails, and empties
        // the watch's log as the iPhone's receipt for each migraine arrives.
        let sender = Container.migraineSender()
        Task { await sender.run() }

        // The newest pressure report the iPhone sent, which the screen shows each time it appears.
        // Started before the session activates (the sender above activates it), as WatchConnectivity
        // hands over the context waiting for the watch as soon as it does. It runs for as long as the
        // app does, so nothing cancels it.
        let receiver = Container.pressureReportReceiver()
        Task { await receiver.run() }

        // The keeper keeps each report the receiver above holds for the complications, and asks them to
        // draw it, for as long as the app runs, so nothing cancels it.
        let keeper = Container.pressureReportKeeper()
        Task { await keeper.run() }

        // Keeps each entry logged, from the screen, the Smart Stack or by Siri, for the Smart Stack's log
        // button, for as long as the app runs, so nothing cancels it.
        let recentLogKeeper = Container.recentLogKeeper()
        Task { await recentLogKeeper.run() }

        // A risk question the iPhone asks may show on the wrist, and its Yes or No reach this app
        // rather than the iPhone's: the same category registered, and the delegate set before the
        // app finishes launching, as the system hands over an answer that woke the app as soon as
        // there is a delegate. A Yes is kept in the watch's log and sent by the sender above; a No
        // goes to the iPhone. Made after the stores are registered, as it resolves the log.
        let riskQuestionResponder = WatchRiskQuestionResponder()
        self.riskQuestionResponder = riskQuestionResponder
        riskQuestionResponder.register(on: .current())
    }

    /// What brings the iPhone's newest report to the screen and the complications.
    private struct ReportDelivery {
        /// Asks for the report as the app comes to the front.
        @ConstructorInjected(Container.pressureReportRequester) var requester: PressureReportRequester
        /// Takes in what the iPhone sent while the app is in the background.
        @ConstructorInjected(Container.watchBackgroundDelivery) var background: WatchBackgroundDelivery
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                // In a task of its own rather than the view's, which would cancel it as the wrist drops:
                // the recorder asks the system for time to finish and stops itself when that runs out.
                .onChange(of: scenePhase, initial: true) {
                    guard scenePhase == .active else { return }
                    let movementRecorder = movementRecorder
                    Task { await movementRecorder.run() }
                    // The iPhone fills first when its weather is old, so the answer can take some
                    // seconds; the screen shows the report it holds meanwhile.
                    let requester = reports.requester
                    Task { await requester.request() }
                }
        }
        // The system launches or wakes the app in the background for what the iPhone sent, a report
        // for the watch face above all, and may suspend it as soon as this returns: only once the
        // report is kept and the complications were asked to draw it. The loops init() started do the
        // work.
        .backgroundTask(.watchConnectivity) { [background = reports.background] in
            await background.complete()
        }
    }
}
