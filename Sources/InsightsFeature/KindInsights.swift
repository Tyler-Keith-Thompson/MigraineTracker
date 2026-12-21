import CalendarService
import Foundation
import InsightsModule
import MigraineLog
import PressureHistory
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

    // Concurrent, off the main actor: a year of hours made into examples and checked against every
    // event is the heaviest work the screen does, and the screen must keep scrolling meanwhile.
    /// The insights of each kind of pain in `entries`, in the categories' order, read from the hours
    /// of `history` in `hours`, as they stand at the end of `hours`; none with no entries.
    ///
    /// - Parameters:
    ///   - entries: Every entry logged.
    ///   - history: The pressure history from the feature span before `hours` to their end.
    ///   - hours: The hours the episodes and their controls are read in, up to now.
    ///   - calendar: The person's calendar, whose days and weeks count.
    ///   - calendarLoad: How busy each day of the person's calendar is, or `nil` unless they let the
    ///     app read it.
    /// - Throws: `CancellationError` when the task is cancelled before every kind is worked out.
    @concurrent
    static func analyzing(
        _ entries: [MigraineEntry],
        history: [PressureHistoryEntry],
        hours: Range<Date>,
        calendar: Calendar,
        calendarLoad: CalendarLoad?
    ) async throws(CancellationError) -> [KindInsights] {
        guard !entries.isEmpty else { return [] }
        // Only the hours the analysis reads matter, and the training set reads each from its own
        // readings, so one set with no labels serves every kind. Its default horizon is above 0, so
        // it never throws.
        let examples = (try? TrainingSet(
            entries: history,
            migraineStarts: [],
            hours: hours,
            calendar: calendar,
            holidays: PublicHolidays.known(in: calendar.locale ?? .autoupdatingCurrent),
            calendarLoad: calendarLoad
        ).examples) ?? []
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
                    now: hours.upperBound,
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
