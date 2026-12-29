import Afluent
import DependencyInjection
import MigraineLog
import Mockable
import os

/// The Smart Stack's side of ``RecentEntries``: each change to what was logged lately, from the screen, the
/// Smart Stack or by Siri, is kept where the widget extension reads it, and the widgets are asked to draw it.
@Mockable
public protocol RecentLogKeeper: Sendable {
    /// Gives ``RecentEntries`` the record the last launch kept, then keeps each change to it, and asks the
    /// widgets for a new timeline after each, until the task calling it is cancelled.
    ///
    /// A record that couldn't be kept is logged and dropped, and the widgets aren't asked again: they
    /// still show the one kept before. The next change is kept as usual.
    ///
    /// Call it once, as the app launches.
    func run() async

    /// Waits until ``run()`` has given ``RecentEntries`` the last launch's record and is done with the
    /// newest change: kept, with the widgets asked for a new timeline, or found that it couldn't be kept.
    /// It returns at once when that is so already, and when the task calling it is cancelled.
    func waitUntilNewestKept() async
}

// The shape PressureReportKeeper has, for the same reasons.
struct _RecentLogKeeper: RecentLogKeeper {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "RecentLogKeeper")
    @ConstructorInjected(Container.recentEntries) private var recentEntries: RecentEntries
    @ConstructorInjected(Container.recentLogStore) private var store: RecentLogStore
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @ConstructorInjected(Container.watchTransferTimelineReloader) private var timelines: TimelineReloader
    /// The last record `run()` was done with, or `nil` before the first.
    private let done = CurrentValueSubject<RecentLog?>(nil)

    func run() async {
        var kept = await restored()
        do {
            for try await log in recentEntries.changes() {
                // Equal at launch, when the widgets show it already.
                if log != kept, await keep(log) { kept = log }
                done.send(log)
            }
        } catch {
            // The subject never fails; a cancelled read ends the loop.
            Self.logger.debug("Reading what was logged lately ended")
        }
    }

    // The record is read again at each turn: a change made meanwhile takes the place of the one waited
    // for, and the loop above comes to it in its order.
    func waitUntilNewestKept() async {
        do {
            for try await log in done where log == recentEntries.log {
                return
            }
        } catch {
            // The subject never fails; a cancelled wait ends the loop.
            Self.logger.debug("Waiting for the newest record to be kept ended")
        }
    }

    /// Gives ``RecentEntries`` the record the last launch kept.
    ///
    /// - Returns: The record the store holds, or an empty one when it can't be read, so nothing is written
    ///   over it until something is logged.
    private func restored() async -> RecentLog {
        do {
            let kept = try await store.newest().execute()
            recentEntries.restore(kept, at: clock.now)
            return kept
        } catch {
            Self.logger.error("Couldn't read what the last launch kept for the widgets")
            return RecentLog()
        }
    }

    /// Keeps `log` and asks the widgets for a new timeline.
    ///
    /// - Returns: Whether it was kept.
    private func keep(_ log: RecentLog) async -> Bool {
        do {
            try await store.keep(log).execute()
        } catch {
            // Nothing of the record is logged: it says what the person logged.
            Self.logger.error("Couldn't keep the newest record for the widgets")
            return false
        }
        timelines.reloadAllTimelines()
        return true
    }
}

extension Container {
    // Cached: the app runs one for as long as it runs, and what waits for it must wait for that one.
    /// What keeps each change to what was logged lately for the Smart Stack's log button.
    public static let recentLogKeeper = Factory(scope: .cached) { _RecentLogKeeper() as RecentLogKeeper }
}
