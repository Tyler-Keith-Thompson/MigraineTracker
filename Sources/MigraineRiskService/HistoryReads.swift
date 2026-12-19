import CalendarService
import Foundation
import PressureHistory
import TrainingSetModule

// A value read once a risk, and fed through `inout`: the job reads the history for the first kind
// that needs it and gives the same answer, or the same failure, to the rest.
// The calendar is read here, as the training set is made, rather than kept: nothing of it is stored,
// so letting the app read it and taking that back leave nothing behind. Rejected: each day's load
// kept sealed beside the models, which would outlive the person's refusal.
/// The history's two reads for the risks of now: the year a model is fitted to, and the hours its
/// features are read from; and the calendar's load for each.
struct HistoryReads {
    /// The history read, the service's own.
    let history: PressureHistoryStore
    /// The person's calendar, the service's own.
    let calendarService: CalendarService
    /// The time the risks are worked out for.
    let now: Date
    /// The calendar and time zone the person's days are counted in.
    let calendar: Calendar
    /// The public holidays where the person is, if the app knows them.
    let holidays: PublicHolidays?
    private var trainingEntries: Result<[PressureHistoryEntry], any Error>?
    private var trainingLoad: Result<CalendarLoad?, any Error>?
    private var features: Result<TrainingExample.Features?, any Error>?

    // The person's calendar and its region, taken as each risk is worked out, so with the
    // autoupdating calendar a move to another time zone or region counts from the next risk on.
    /// The reads of `history` and `calendarService` for the risks at `now`, the days counted in
    /// `calendar` and the holidays its locale's region keeps, if known; nothing is read until asked
    /// for.
    init(history: PressureHistoryStore, calendarService: CalendarService, now: Date, calendar: Calendar) {
        self.history = history
        self.calendarService = calendarService
        self.now = now
        self.calendar = calendar
        holidays = _MigraineRiskService.holidays(in: calendar.locale ?? .autoupdatingCurrent)
    }

    /// The training set a model of `hours` is fitted to, labelled by `migraineStarts`: the history
    /// of `hours` and the feature span before them, and the calendar's load of their days.
    mutating func trainingSet(hours: Range<Date>, migraineStarts: [Date]) async throws -> TrainingSet {
        try TrainingSet(
            entries: try await training(hours: hours),
            migraineStarts: migraineStarts,
            hours: hours,
            calendar: calendar,
            holidays: holidays,
            calendarLoad: try await trainingCalendarLoad(hours: hours)
        )
    }

    /// The calendar's load of the days of `hours` and the day after, or `nil` when the person hasn't
    /// let the app read it.
    private mutating func trainingCalendarLoad(hours: Range<Date>) async throws -> CalendarLoad? {
        if let trainingLoad { return try trainingLoad.get() }
        let read: Result<CalendarLoad?, any Error>
        do {
            read = .success(try await calendarService.load(in: Self.daysOf(hours), calendar: calendar).execute())
        } catch {
            read = .failure(error)
        }
        trainingLoad = read
        return try read.get()
    }

    /// The history a model of `hours` is fitted to, the feature span before them included.
    private mutating func training(hours: Range<Date>) async throws -> [PressureHistoryEntry] {
        if let trainingEntries { return try trainingEntries.get() }
        let span = DateInterval(start: hours.lowerBound.addingTimeInterval(-_MigraineRiskService.featureSpan), end: hours.upperBound)
        let read: Result<[PressureHistoryEntry], any Error>
        do {
            read = .success(try await history.entries(in: span).execute())
        } catch {
            read = .failure(error)
        }
        trainingEntries = read
        return try read.get()
    }

    /// The features of the newest whole hour in the three hours up to now with a weather reading, or
    /// `nil` when none has one.
    mutating func recentFeatures() async throws -> TrainingExample.Features? {
        if let features { return try features.get() }
        let read: Result<TrainingExample.Features?, any Error>
        do {
            let span = DateInterval(start: now.addingTimeInterval(-_MigraineRiskService.featureSpan), end: now)
            let recent = try await history.entries(in: span).execute()
            let hours = now.addingTimeInterval(-_MigraineRiskService.freshness) ..< now.addingTimeInterval(1)
            let load = try await calendarService.load(in: Self.daysOf(hours), calendar: calendar).execute()
            read = .success(try TrainingSet(
                entries: recent,
                migraineStarts: [],
                hours: hours,
                calendar: calendar,
                holidays: holidays,
                calendarLoad: load
            ).examples.last?.features)
        } catch {
            read = .failure(error)
        }
        features = read
        return try read.get()
    }
}

extension HistoryReads {
    /// The span the calendar is read in for `hours`: from their start to a day past their end, so
    /// the last hour has its next day.
    fileprivate static func daysOf(_ hours: Range<Date>) -> DateInterval {
        DateInterval(start: hours.lowerBound, end: max(hours.lowerBound, hours.upperBound.addingTimeInterval(24 * 60 * 60)))
    }
}
