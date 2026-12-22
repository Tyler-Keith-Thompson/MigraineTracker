import CalendarService
import Foundation
import HealthService
import InsightsModule
import MigraineLog
import TrainingSetModule

/// What came before the episodes of one kind of pain.
struct KindInsights: Hashable, Sendable {
    /// The kind.
    let category: PainKind.Category
    /// What came before its episodes.
    let insights: Insights
    /// What the latest episodes had in common, in the writer's words or the template's, or `nil`
    /// when the screen shows no summary.
    var summary: String?

    /// The insights of each kind of pain in `entries`, in the categories' order, read from
    /// `examples`, as they stand at `now`; none with no entries.
    ///
    /// - Parameters:
    ///   - entries: Every entry logged.
    ///   - examples: The examples of the hours the episodes and their controls are read in.
    ///   - calendar: The person's calendar, whose days and weeks count.
    ///   - now: The end of the hours, up to now.
    /// - Throws: `CancellationError` when the task is cancelled before every kind is worked out.
    static func analyzing(
        _ entries: [MigraineEntry],
        examples: [TrainingExample],
        calendar: Calendar,
        now: Date
    ) throws(CancellationError) -> [KindInsights] {
        guard !entries.isEmpty else { return [] }
        let loggingStart = Insights.loggingStart(of: entries)
        let kinds = Dictionary(grouping: entries.sorted { $0.start > $1.start }, by: \.kind.category)
        var insights: [KindInsights] = []
        for category in kinds.keys.sorted() {
            if Task.isCancelled {
                throw CancellationError()
            }
            insights.append(KindInsights(
                category: category,
                insights: try Insights(
                    examples: examples,
                    episodes: kinds[category] ?? [],
                    calendar: calendar,
                    now: now,
                    loggingStart: loggingStart
                )
            ))
        }
        return insights
    }

    /// The insights of `kind` before any is logged, which say how many to log.
    ///
    /// - Parameters:
    ///   - kind: The kind, the one the one-tap button logs.
    ///   - calendar: The person's calendar.
    ///   - now: The moment the insights stand at.
    /// - Returns: The kind with no episodes.
    /// - Throws: `CancellationError`, as `Insights` can; with no episodes nothing is checked, so in
    ///   practice it doesn't.
    static func unlogged(_ kind: PainKind, calendar: Calendar, now: Date) throws(CancellationError) -> KindInsights {
        KindInsights(category: kind.category, insights: try Insights(examples: [], episodes: [], calendar: calendar, now: now))
    }
}

/// What the person lets the app read beyond the weather, which adds events to check: how busy their
/// calendar is and their Health data.
struct SharedData {
    /// How busy each day of the person's calendar is, or `nil` unless they let the app read it.
    let calendarLoad: CalendarLoad?
    /// The Health data the person lets the app read, from the training set's look-back before the
    /// hours, or none.
    let health: HealthSamples
}
