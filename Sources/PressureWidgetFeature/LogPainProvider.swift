import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import os
import WatchTransfer
import WidgetKit

/// The log widget's timelines: the kind to log, from the newest report, and what was logged lately, both as
/// the watch app kept them in the shared stores.
struct LogPainProvider: TimelineProvider, Sendable {
    private static let logger = Logger(subsystem: "PressureWidgetFeature", category: "LogPainProvider")
    @ConstructorInjected(Container.pressureReportStore) private var reports: PressureReportStore
    @ConstructorInjected(Container.recentLogStore) private var logs: RecentLogStore

    func placeholder(in context: Context) -> LogPainEntry {
        LogPainEntry(date: .now, face: .button(.migraine, wasUnsaved: false))
    }

    // Tasks of their own, as in PressureWidgetProvider: WidgetKit hands a completion.
    func getSnapshot(in context: Context, completion: @escaping @Sendable (LogPainEntry) -> Void) {
        Task {
            let now = Date.now
            // The first entry is always the one for `now`; the fallback never runs.
            completion(await timeline(at: now).entries.first ?? LogPainEntry(date: now, face: .unreadable))
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<LogPainEntry>) -> Void) {
        Task {
            completion(await timeline(at: .now))
        }
    }

    // The app asks for a new timeline after each report and each entry it keeps, so none is asked for here
    // but when a store couldn't be read, as before the watch's first unlock.
    /// The timeline from what the stores hold, from `now`: an entry for `now`, and one for each moment an
    /// entry logged, or a failure to log, grows too old to show.
    ///
    /// With no report yet the kind is a migraine. When the report can't be read there is no button, and when
    /// what was logged can't be, the button shows as if nothing was; the stores are read again after
    /// ``PressureWidgetProvider/unreadableRetryInterval``.
    ///
    /// - Parameter now: When the timeline starts.
    func timeline(at now: Date) async -> Timeline<LogPainEntry> {
        let retry = TimelineReloadPolicy.after(now.addingTimeInterval(PressureWidgetProvider.unreadableRetryInterval))
        let kind: PainKind
        do {
            kind = try await reports.newest().execute()?.mainKind ?? .migraine
        } catch {
            Self.logger.error("Couldn't read the report kept for the log button")
            return Timeline(entries: [LogPainEntry(date: now, face: .unreadable)], policy: retry)
        }
        do {
            let log = try await logs.newest().execute()
            let changes = log.changes(of: kind, after: now)
            let entries = ([now] + changes).map { LogPainEntry(date: $0, face: LogPainFace(kind, log: log, at: $0)) }
            return Timeline(entries: entries, policy: .never)
        } catch {
            Self.logger.error("Couldn't read what was logged lately for the log button")
            return Timeline(entries: [LogPainEntry(date: now, face: .button(kind, wasUnsaved: false))], policy: retry)
        }
    }
}

extension RecentLog {
    /// The moments after `now` at which an entry of `kind`, or a failure to log one, grows too old to show,
    /// earliest first.
    fileprivate func changes(of kind: PainKind, after now: Date) -> [Date] {
        (entries + [unsaved].compactMap(\.self))
            .filter { $0.kind == kind }
            // A second past the window, as an entry exactly that old still counts.
            .map { $0.start.addingTimeInterval(MigraineEntry.repeatWindow + 1) }
            .filter { $0 > now }
            .sorted()
    }
}
