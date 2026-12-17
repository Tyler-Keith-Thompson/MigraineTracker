import Afluent
import DependencyInjection
import Foundation
import os
import WatchTransfer
import WidgetKit

/// The complications' timelines: the newest report the watch app kept, read from the shared store.
struct PressureWidgetProvider: TimelineProvider, Sendable {
    private static let logger = Logger(subsystem: "PressureWidgetFeature", category: "PressureWidgetProvider")
    @ConstructorInjected(Container.pressureReportStore) private var store: PressureReportStore

    // While a report is fresh the faces wait for the next one, which the watch app asks them to
    // reload for. Once it is old they say how old, and an hourly reload keeps the hours right.
    /// How long a timeline with a report lasts before the complications ask for a new one: an hour.
    static let reloadInterval: TimeInterval = 60 * 60

    /// How long the placeholder shown for a store that couldn't be read lasts before the complications
    /// read it again: 15 minutes.
    static let unreadableRetryInterval: TimeInterval = 15 * 60

    func placeholder(in context: Context) -> PressureWidgetEntry {
        PressureWidgetEntry(date: .now, report: nil)
    }

    // A task of its own, as WidgetKit hands a completion rather than awaiting: the store's work is
    // async. The provider is Sendable, so the task may hold it.
    func getSnapshot(in context: Context, completion: @escaping @Sendable (PressureWidgetEntry) -> Void) {
        Task {
            let now = Date.now
            // The first entry is always the one for `now` (timeline(for:at:)); the fallback never runs.
            completion(await timeline(at: now).entries.first ?? PressureWidgetEntry(date: now, report: nil))
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<PressureWidgetEntry>) -> Void) {
        Task {
            completion(await timeline(at: .now))
        }
    }

    /// The timeline from what the store holds, as it reads at `now`.
    ///
    /// - Parameter now: When the timeline starts.
    /// - Returns: The timeline ``timeline(for:at:)`` makes of what reading the store gave.
    func timeline(at now: Date) async -> Timeline<PressureWidgetEntry> {
        Self.timeline(for: await stored(), at: now)
    }

    /// The timeline for what reading the store gave, from `now`.
    ///
    /// Its first entry is `now`. While a report is no older than ``PressureWidgetLabel/staleAge``, a
    /// second entry follows the moment it grows older, so the faces say how old it is from then on. With a
    /// report the complications reload after ``reloadInterval``. Without one they show the placeholder:
    /// until the watch app keeps the first when there is none yet, or for ``unreadableRetryInterval`` when
    /// the store couldn't be read.
    ///
    /// - Parameters:
    ///   - stored: The newest report, none, or a store that couldn't be read.
    ///   - now: When the timeline starts.
    /// - Returns: The entries and when to ask for the next timeline.
    static func timeline(for stored: StoredReport, at now: Date) -> Timeline<PressureWidgetEntry> {
        switch stored {
        case .report(let report):
            // A second past the threshold, as a report exactly that old isn't old yet.
            let stale = report.timestamp.addingTimeInterval(PressureWidgetLabel.staleAge + 1)
            let dates = stale > now ? [now, stale] : [now]
            return Timeline(
                entries: dates.map { PressureWidgetEntry(date: $0, report: report) },
                policy: .after(now.addingTimeInterval(reloadInterval))
            )
        case .none:
            // The keeper asks for a new timeline once the watch app keeps the first report.
            return Timeline(entries: [PressureWidgetEntry(date: now, report: nil)], policy: .never)
        case .unreadable:
            // The report may be there but locked away (before the first unlock after a restart), and
            // the keeper won't ask again until the next report arrives, so the faces read again soon.
            return Timeline(
                entries: [PressureWidgetEntry(date: now, report: nil)],
                policy: .after(now.addingTimeInterval(unreadableRetryInterval))
            )
        }
    }

    /// What the store holds: its report, none, or ``StoredReport/unreadable`` when it can't be read.
    private func stored() async -> StoredReport {
        do {
            guard let report = try await store.newest().execute() else { return .none }
            return .report(report)
        } catch {
            Self.logger.error("Couldn't read the report kept for the complications")
            return .unreadable
        }
    }
}
