import BarometerService
import Foundation
import Hunches
import InsightsModule
import MigraineLog
import PressureHistory
import TrainingSetModule

/// What the insights screen works out from what it reads: each kind's insights, and how each of the
/// person's hunches holds up.
struct Analysis: Sendable {
    /// What the screen read, which the analysis works from.
    struct Reads: Sendable {
        /// Every entry logged.
        let entries: [MigraineEntry]
        /// The pressure history from the feature span before ``hours`` to their end.
        let history: [PressureHistoryEntry]
        /// The hours the episodes and their controls are read in, up to now.
        let hours: Range<Date>
        /// The person's calendar, whose days and weeks count.
        let calendar: Calendar
        /// What the person lets the app read beyond the weather.
        let shared: SharedData
        /// The person's hunches.
        let hunches: [Hunch]
        /// The forecast's readings from now, none when it wasn't read.
        let forecast: [PressureReading]
    }

    /// Each kind's insights, in the categories' order.
    let kinds: [KindInsights]
    /// Each hunch with how it holds up, in the order kept.
    let hunches: [HunchInsight]

    // Concurrent, off the main actor: a year of hours made into examples and checked against every
    // event is the heaviest work the screen does, and the screen must keep scrolling meanwhile. Only
    // the hours the analysis reads matter, and the training set reads each from its own readings, so
    // one set with no labels serves every kind and every hunch.
    // The forecast's hours from a set of their own over the last day, with the forecast, rather than
    // the year's set with it: the year's examples stay as the patterns have always read them, and a
    // forecast hour's changes need only the day before it.
    /// The insights of each kind of pain in what was `read` and the check of each of its hunches, as
    /// they stand at the end of its hours.
    ///
    /// - Parameter read: What the screen read.
    /// - Throws: `CancellationError` when the task is cancelled before everything is worked out.
    @concurrent
    static func analyzing(_ read: Reads) async throws(CancellationError) -> Analysis {
        let (entries, history, hours, calendar) = (read.entries, read.history, read.hours, read.calendar)
        let (shared, hunches, forecast) = (read.shared, read.hunches, read.forecast)
        guard !entries.isEmpty || !hunches.isEmpty else { return Analysis(kinds: [], hunches: []) }
        // The default horizon is above 0, so it never throws.
        let examples = (try? TrainingSet(
            entries: history,
            migraineStarts: [],
            hours: hours,
            calendar: calendar,
            holidays: PublicHolidays.known(in: calendar.locale ?? .autoupdatingCurrent),
            calendarLoad: shared.calendarLoad,
            health: shared.health
        ).examples) ?? []
        let kinds = try KindInsights.analyzing(entries, examples: examples, calendar: calendar, now: hours.upperBound)
        let lastDay = max(hours.lowerBound, hours.upperBound.addingTimeInterval(-24 * 60 * 60)) ..< hours.upperBound
        let forecastHours = hunches.isEmpty || forecast.isEmpty ? [] : (try? TrainingSet(
            entries: history,
            migraineStarts: [],
            hours: lastDay,
            calendar: calendar,
            forecast: forecast
        ).forecastHours) ?? []
        var checked: [HunchInsight] = []
        for hunch in hunches {
            if Task.isCancelled {
                throw CancellationError()
            }
            checked.append(HunchInsight(hunch: hunch, check: try HunchCheck(
                hunch: hunch,
                examples: examples,
                forecastHours: forecastHours,
                entries: entries,
                calendar: calendar,
                now: hours.upperBound
            )))
        }
        return Analysis(kinds: kinds, hunches: checked)
    }
}
