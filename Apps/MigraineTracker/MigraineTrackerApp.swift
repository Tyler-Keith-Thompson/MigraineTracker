import DebugDrawer
import DebugDrawerAnalyticsPlugin
import DebugDrawerAppInfoPlugin
import DebugDrawerConsolePlugin
import DebugDrawerPerformancePlugin
import DebugDrawerUserDefaultsPlugin
import CrashReporting
import DependencyInjection
import DesignSystem
import Afluent
import EnvelopeEncryption
import FeatureFlags
import Foundation
import HistoryBackfill
import Hunches
import MigraineLog
import MigraineRiskService
import os
import Persistence
import PostHogFlags
import PressureHistory
import RemoteLogging
import RiskQuestionModule
import RootFeature
import SharingRecord
import SwiftUI
import SwiftUITracking
import Trackers
import URLMacro
import UsageAnalytics
import UserNotifications
import WatchTransfer

// Debug builds alone link them (BUILD.bazel), so a release binary holds none of the sample data
// and none of the drawer's analytics destination.
#if DEBUG
    import CrashReportingDrawer
    import MedicationEventsDrawer
    import SampleDataDrawer
    import UsageAnalyticsDrawer
#endif

/// The app: the composition root, where production registers what it swaps in for a module's
/// default (`Container.x.register { … }` in `init()`, before the first view resolves it).
@main
struct MigraineTrackerApp: App {
    private static let logger = Logger(subsystem: "MigraineTrackerApp", category: "MigraineTrackerApp")
    // In step with BGTaskSchedulerPermittedIdentifiers in Info.plist (info_plist_test pins it): the
    // bundle identifier and ".weatherfill".
    private static let weatherFillTask = "io.github.tyler-keith-thompson.migrainetracker.weatherfill"
    // PostHog's public project key: write-only, it sends events to the project and reads nothing,
    // and every PostHog client ships it in its app, so it is no secret to keep out of the source.
    private static let postHogProjectToken = "phc_DgArj5GJ9ZcAjvBxKu9HjGMAgXafuKFZU7QfAq4wjWKA"
    // PostHog's US Cloud, where the project is.
    private static let postHogHost = #URL("https://us.i.posthog.com")
    // Sentry's DSN, its public client key: it sends reports to the project and reads nothing, and
    // every Sentry client ships it in its app, so it is no secret to keep out of the source.
    private static let sentryDSN = "https://4d91c4a95c62e006585b89aca2779b71@o4511079902806016.ingest.us.sentry.io/4512652483887104"
    @Environment(\.scenePhase) private var scenePhase
    // Lazy rather than @ConstructorInjected: the schedule resolves the fill, which resolves the
    // stores, so it must not resolve before init() registers the stores on disk. Its first read is
    // in init(), after them.
    @LazyInjected(Container.weatherFillSchedule) private var weatherFillSchedule: WeatherFillSchedule
    private let keySharing: KeySharingTrigger
    private let deviceSync: DeviceSyncTrigger
    // Made in init() after startAnalytics() registers the client's record store and destination,
    // which the client resolves as it is made.
    private let analytics: AppAnalytics
    // Kept here, as the notification center holds its delegate weakly.
    private let riskQuestionResponder: RiskQuestionResponder

    init() {
        // No data key is made until key sharing has looked in the person's iCloud for another of
        // their devices' key: a key made first would start a second history beside theirs. Each
        // pass opens it unless it finds such a key; this device then waits for that one, wrapped
        // to its own key. Registered before anything resolves the data key store, which reads it.
        // A migraine the person logs makes a key even so (DataKeyCreationGate.Purpose), so the
        // one-tap log never waits on another device.
        let creationGate = DataKeyCreationGate(held: true)
        Container.dataKeyCreationGate.register { creationGate }
        let keySharing = KeySharingTrigger()
        self.keySharing = keySharing

        // Usage analytics, off until the person turns it on, then sent to PostHog. Started here,
        // as the lazily injected schedule read below can't be read until every stored property,
        // this one included, has a value.
        analytics = Self.startAnalytics()

        // Remote flags from the same PostHog project, evaluated only while the person shares how
        // they use the app. Registered before remote logging's shipper is made, as it reads its
        // least severe level from them.
        Self.startFlags()

        // What went wrong, sent to Axiom under the same consent: while the person shares how they
        // use the app, the app's own entries at notice level and above (or the level the remote
        // flag lowers it to), as the system's log composed them. Nothing goes from a build given
        // no token. It runs for as long as the app does, so nothing cancels it.
        let remoteLogging = AppRemoteLogging()
        Task { await remoteLogging.run() }
        // Crash reports go to Sentry only while the person shares how they use the app, the one
        // switch for both: nothing starts before they opt in, and opting out closes the SDK and
        // deletes what it kept. Started this early so a crash in the rest of the launch is caught
        // once they have. It follows the choice for as long as the app runs, so nothing cancels it.
        let crashReporter = Container.crashReporter()
        let consent = analytics.client.grantUpdates()
        let crashReporting = Self.crashReportingConfiguration
        Task { await crashReporter.run(crashReporting, following: consent) }

        // How long the app's own work takes and how often it fails, traced and timed under the same
        // consent and token, and sent to Axiom: the tracing and metrics systems bootstrapped here,
        // before the work below starts, and the exporter run for as long as the app runs.
        let telemetry = AppTelemetry()
        telemetry.bootstrap()
        Task { await telemetry.run() }

        // Runs before anything resolves the stores, so keep them out of this struct's injected
        // properties: they initialize first.
        Self.registerFilesOnDisk()

        // Made after the stores on disk and the state file are registered, as it resolves them.
        let deviceSync = DeviceSyncTrigger()
        self.deviceSync = deviceSync

        // The risk questions' Yes and No, answered from the lock screen: the category registered and
        // the delegate set before the app finishes launching, as the system hands over an answer that
        // woke the app as soon as there is a delegate. Made after the stores on disk are registered,
        // as the answer handler resolves them.
        let riskQuestionResponder = RiskQuestionResponder()
        self.riskQuestionResponder = riskQuestionResponder
        UNUserNotificationCenter.current().setNotificationCategories([RiskQuestionCategory.notificationCategory])
        UNUserNotificationCenter.current().delegate = riskQuestionResponder

        // What the Apple Watch sends: migraines, kept in the log registered above, each once however
        // often it arrives, with a receipt back to the watch once kept, and the watch barometer's
        // readings, kept in the history registered above, each once. Made after the stores on disk
        // are registered, as it resolves them as it is made, and started before the app finishes
        // launching, as WatchConnectivity hands over what arrived while the app wasn't running as soon
        // as the session activates. It runs for as long as the app does, so nothing cancels it.
        // Health gets each migraine when the home screen next copies the log there. A No to a risk
        // question tapped on the watch goes to the same handler as one tapped here, registered
        // before the inbox resolves it.
        Container.watchRiskQuestionAnswerHandler.register { Container.riskQuestionAnswerHandler() }
        let watchInbox = Container.watchInbox()
        Task { await watchInbox.run() }

        // A pass at launch, as well as each time the app comes to the front: a process the system
        // starts in the background, for what the watch sends or for a background refresh, never
        // comes to the front, and the gate would stay held for as long as it runs, so the watch
        // barometer's readings it receives couldn't be kept. In a launch to the front it runs
        // beside the one the scene's first activation runs; passes take turns, and the second
        // finds nothing new to write.
        // The sync with the person's other devices follows it: it waits for a data key, which the
        // pass may bring. In the simulator, which can't reach CloudKit, it says it isn't syncing.
        Task {
            await keySharing.share()
            await deviceSync.sync()
        }

        // The weather's newest sea-level pressure, its trend and the migraine risk, sent to the watch
        // now, after each fill, each time the person picks a unit and each time the risk is worked
        // out. It runs apart from the background refresh task, so the report after a background fill
        // leaves only if the app is still running once the fill has stored; otherwise it leaves the
        // next time the app runs. Subscribed here, before the sender reads the history, so a fill
        // that lands meanwhile isn't missed.
        //
        // The migraine risk works itself out again at once and after each fill, notifying the person
        // when it turns high, and the report carries each risk's level. Both subscribe here, before
        // either reads the history, for the same reason.
        let riskService = Container.migraineRiskService()
        let reportSender = Container.pressureReportSender()
        let fillsForRisk = Container.storedWeatherReadings().subscription()
        let storedReadings = Container.storedWeatherReadings().subscription()
        let risks = riskService.risks()
        Task { await riskService.run(after: fillsForRisk) }
        Task { await reportSender.run(after: storedReadings, risks: risks) }

        // The system calls a background task's handler only when it was registered before the app
        // finished launching. Each background refresh works the risk out after its fill and waits
        // for it, so a notification of a high risk goes out before the system suspends the app,
        // rather than at the next launch.
        // Before each background fill, a pass when this device holds no data key yet, so what the
        // fill stores has a key to be sealed under; with a key, the launch's pass above runs beside
        // the fill instead.
        weatherFillSchedule.registerBackgroundFill(
            identifier: Self.weatherFillTask,
            beforeFill: { DeferredTask { await keySharing.shareUnlessHoldingDataKey() }.eraseToAnyUnitOfWork() },
            afterFill: { riskService.assessment().eraseToAnyUnitOfWork().map { _ in } }
        )

        // Debug builds only: release builds have no install calls, and DebugDrawer's own API
        // compiles to no-ops there.
        #if DEBUG
            AnalyticsEvents.install()
            DebugDrawer.shared.installAppInfo()
            DebugDrawer.shared.installConsole()
            Self.limitConsole()
            DebugDrawer.shared.installPerformance()
            UserDefaultsBrowser.install()
            // Made after the stores on disk are registered above: it resolves its stores as it is
            // made, so it seeds and clears those.
            DebugDrawer.shared.registerGlobal(SampleDataPlugin())
            // The raw dose events HealthKit returns, to see how it records an undone dose (MT-95).
            DebugDrawer.shared.registerGlobal(MedicationEventsPlugin())
            // A non-fatal error through the crash reporter, to see one reach Sentry on a device.
            DebugDrawer.shared.registerGlobal(CrashReportingPlugin())
        #endif
    }

    #if DEBUG
        /// The most lines the debug drawer's console keeps, and draws, at once.
        static let consoleLineCapacity = 300
        /// The most bytes of text the debug drawer's console keeps, and draws, at once.
        static let consoleByteCapacity = 128 * 1024

        // DebugDrawer's console (0.1.5 and 0.1.6) draws every line it keeps, 2,000 by default, in
        // one TextKit 2 text view that scrolls to its end from inside the text's own layout: a new
        // content size scrolls, the scroll lays the text out again, which changes the content
        // size. On the owner's iPhone that never settled, and the watchdog ended the app (MT-120,
        // Sentry's HEADFRONT-1). Fewer lines keep each pass short and leave fewer estimated
        // heights to correct, so it settles. Earlier launches' lines stay under Previous.
        /// Holds the debug drawer's console to ``consoleLineCapacity`` lines and
        /// ``consoleByteCapacity`` bytes.
        private static func limitConsole() {
            do {
                try ConsoleLogStore.shared.setCapacity(consoleLineCapacity)
                try ConsoleLogStore.shared.setByteCapacity(consoleByteCapacity)
            } catch {
                // Neither limit is negative, the one thing either call refuses.
                logger.error("The debug drawer's console wasn't limited: \(String(describing: error), privacy: .public)")
            }
        }
    #endif

    /// Registers the stores, the model and the sync's state kept on disk, in Application Support.
    private static func registerFilesOnDisk() {
        // The history and the migraine log outlive the app: kept in Application Support, which the
        // system never clears, unlike Caches. Each store leaves its own files out of backups.
        Container.pressureHistoryStore.register {
            Container.pressureHistoryFileStore(.applicationSupportDirectory.appending(path: "PressureHistory.store"))
        }
        // Beside it, sealed under the same data key.
        Container.migraineLogStore.register {
            Container.migraineLogFileStore(.applicationSupportDirectory.appending(path: "MigraineLog.store"))
        }
        // The person's hunches beside them, sealed under the same data key: what they think sets off
        // their pain is health data too.
        Container.hunchStore.register {
            Container.hunchFileStore(.applicationSupportDirectory.appending(path: "Hunches.store"))
        }

        // The migraine model fitted to the person's history, beside the log, sealed under the same
        // data key: it is health data too.
        Container.migraineModelStore.register {
            Container.migraineModelFileStore(.applicationSupportDirectory.appending(path: "MigraineRisk.model"))
        }

        // The identifiers of the migraines received from the watch, so one deleted in History doesn't
        // come back when the watch sends it again; beside the log, protected as it is.
        Container.receivedMigraineIDs.register {
            Container.receivedMigraineIDsFile(.applicationSupportDirectory.appending(path: "ReceivedMigraineIDs"))
        }

        // Where the sync with the person's other devices stands between launches (its iCloud
        // account, where it left off, the records waiting for a key), beside the stores it syncs,
        // protected as they are.
        Container.syncStateStore.register {
            Container.syncStateFile(.applicationSupportDirectory.appending(path: "DeviceSync.state"))
        }
    }

    /// Registers usage analytics' record store, PostHog as its server and, in debug builds, the
    /// drawer as its destination on the device, then makes the client over them and bootstraps its
    /// tracker.
    ///
    /// - Returns: The client's holder, made after the registrations.
    private static func startAnalytics() -> AppAnalytics {
        // Usage analytics, off until the person turns it on (UsageAnalytics). Each record waits on
        // the disk until delivered, in Traffluent's own directory in Application Support, out of
        // backups and protected until first unlock, so a tracked event isn't lost to the app being
        // stopped; while the person is opted out nothing is written there, and nothing is sent.
        Container.analyticsRecordStore.register {
            do {
                return try SegmentStore()
            } catch {
                // In memory alone then: a few usage events lost to the app being stopped beat no
                // analytics.
                Self.logger.error("The analytics store didn't open: \(String(describing: error), privacy: .public)")
                return nil
            }
        }
        // What PostHog and Axiom took, recorded on the device for Settings to show, sealed in a file
        // out of backups and protected until first unlock. Registered before PostHog's destination,
        // which resolves it as it is made.
        Container.sharingRecordStore.register {
            Container.sharingRecordFileStore(.applicationSupportDirectory.appending(path: "SharingRecord.store"))
        }
        // Every build sends each record to PostHog, debug builds too, so what the drawer shows can
        // be checked against what PostHog received.
        do {
            let postHog = try PostHogDestination(projectToken: postHogProjectToken, host: postHogHost)
            Container.analyticsServerDestination.register { postHog }
        } catch {
            // The token and host are constants, so this is a build's bug: the records then go
            // nowhere but the drawer, and are forgotten as delivered.
            logger.error("PostHog's destination couldn't be made: \(String(describing: error), privacy: .public)")
        }
        // Debug builds also show each record in the drawer's Analytics plugin.
        #if DEBUG
            Container.analyticsDestination.register { DebugDrawerDestination() }
        #endif
        let analytics = AppAnalytics()
        // The tracker every view tracks through (body), and the one code outside a view reaches
        // through Tracker.current. Set once per process, here.
        do {
            try Tracker.bootstrap(analytics.client.tracker)
        } catch {
            logger.error("A tracker was bootstrapped before the app's")
        }
        return analytics
    }

    /// Where crash reports go, each naming this build: its bundle identifier, version and build
    /// number, and whether it is a debug or a release build.
    private static var crashReportingConfiguration: CrashReportingConfiguration {
        let info = Bundle.main.infoDictionary ?? [:]
        #if DEBUG
            let environment = CrashReportingEnvironment.debug
        #else
            let environment = CrashReportingEnvironment.release
        #endif
        return CrashReportingConfiguration(
            dsn: sentryDSN,
            release: CrashReportingConfiguration.release(
                bundleIdentifier: Bundle.main.bundleIdentifier ?? "",
                version: info["CFBundleShortVersionString"] as? String ?? "",
                build: info["CFBundleVersion"] as? String ?? ""
            ),
            environment: environment
        )
    }

    /// Registers the feature flags PostHog evaluates as the flags remote logging reads, and runs
    /// their vendor for as long as the app runs.
    ///
    /// Made after usage analytics' client, whose consent and identifier the vendor reads.
    private static func startFlags() {
        do {
            let vendor = try PostHogVendor(projectToken: postHogProjectToken, host: postHogHost)
            let flags = FlagClient(vendor: vendor)
            Container.remoteLoggingFlagClient.register { flags }
            // Runs for as long as the app does, so nothing cancels it.
            Task { await vendor.run() }
        } catch {
            // The token and host are constants, so this is a build's bug: every flag then reads its
            // default.
            logger.error("PostHog's flags vendor couldn't be made: \(String(describing: error), privacy: .public)")
        }
    }

    /// Runs `keySharing`'s pass, when there is one to run, then a pass of the sync.
    private static func share(_ keySharing: KeySharingTrigger?, thenSync deviceSync: DeviceSyncTrigger) async {
        await keySharing?.share()
        await deviceSync.sync()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // The device's kind, for every screen's words under it: "this iPad" on an iPad.
                .environment(\.deviceName, UIDevice.current.userInterfaceIdiom.deviceName)
                .debugDrawer()
                .debugDrawerTrigger()
                // Outermost of the views' modifiers, so every view under it tracks through the
                // app's tracker.
                .tracker(analytics.client.tracker)
                // While the app is in front, the history fills from the weather source at once and
                // every 15 minutes (the first time, 90 days back); leaving it cancels the fills and
                // asks for a background refresh instead.
                .task(id: scenePhase) {
                    switch scenePhase {
                    case .active:
                        // A pass each time the app comes to the front. The fill stores what it
                        // fetches sealed under the data key, so it waits for the pass when this
                        // device holds none yet, as the pass may bring the key or open the gate;
                        // otherwise the two run side by side, so a slow iCloud doesn't hold up the
                        // weather. Leaving the front cancels all of it.
                        // The sync follows the pass, as at launch, beside the fill.
                        let holdsDataKey = await keySharing.holdsDataKey()
                        if !holdsDataKey {
                            await keySharing.share()
                        }
                        async let shared: Void = Self.share(holdsDataKey ? keySharing : nil, thenSync: deviceSync)
                        await weatherFillSchedule.fillWhileActive()
                        await shared
                    case .background:
                        weatherFillSchedule.scheduleBackgroundFill(identifier: Self.weatherFillTask)
                        // The usage events tracked so far written and flushed to the disk, as the
                        // system may stop the app from here on.
                        await analytics.client.synchronize()
                    default:
                        return
                    }
                }
        }
    }
}
