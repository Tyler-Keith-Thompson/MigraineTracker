import Afluent
import BarometerService
import CalendarService
import Clocks
import Foundation
import HealthService
import LocationService
import MigrainePrediction
import os
import PressureHistory
import Telemetry
import TrainingSetModule
import WatchMovement
import WeatherHistory

// A value read once a risk, and fed through `inout`: the job reads the history for the first kind
// that needs it and gives the same answer, or the same failure, to the rest.
// The calendar is read here, as the training set is made, rather than kept: nothing of it is stored,
// so letting the app read it and taking that back leave nothing behind. Rejected: each day's load
// kept sealed beside the models, which would outlive the person's refusal. Health is read the same
// way, and a failure to read it leaves it out rather than failing the risk: it is optional, as the
// person may share none of it. A model fitted without it is not kept, though (fittedWithoutHealth),
// as a read that fails for now, as before the first unlock, would leave it out for the hour; a read
// that leaves out the same kinds or doses as the last partial one counts as complete
// (LastHealthReadGaps), so a gap that never closes costs one fit again rather than every one.
// Rejected: failing the risk, which would leave the person with none while Health can't be read.
// The watch's hours of movement are read and left out the same way, but for the gaps: their read
// gives all or nothing.
// A cancellation is no failure to read: it stops the risk, as the calendar's does.
// The forecast is read with the recent hours, at the last place the weather fill knows, and a
// failure leaves it out the same way: the risk is still worked out, its hours ahead missing, as
// the model was fitted with indicators for them. Rejected: failing the risk, which would leave the
// person with none whenever the network is down, though the history alone still tells one.
// The forecast is given `forecastTimeout` and no longer: the risk runs in a job of the service's
// queue that no caller can cancel, so a request that hangs on a slow network would hold Home's
// first risk, and a background refresh past the time the system gives it, as the fill awaits the
// risk. Ten seconds: an answer that slow is rare and the forecast is optional; a timeout throws
// Afluent's TimeoutError, which is left out like any failure and counted apart from a failed
// request (StageTiming.countFailure, by the error's case). Rejected: a timeout on
// the whole risk (the history alone still tells one), and a shorter wait (a phone on a weak signal
// often takes a few seconds).
/// The history's two reads for the risks of now: the year a model is fitted to, and the hours its
/// features are read from, with the forecast after them; the calendar's load, the Health data
/// and the watch's movement for each; and the examples the weather around now is matched against the
/// episodes' with.
struct HistoryReads {
    // Internal rather than private, as the reads in HistoryReads+Health.swift log too.
    static let logger = Logger(subsystem: "MigraineRiskService", category: "HistoryReads")
    /// The history read, the service's own.
    let history: PressureHistoryStore
    /// The person's calendar, the service's own.
    let calendarService: CalendarService
    /// The person's Health data, the service's own.
    let healthService: HealthService
    /// The hours of movement the watch sent, the service's own.
    let movementStore: MovementHourStore
    /// The hours the person answered No to a question at, read when a model is first fitted.
    var negativeAnswers: NegativeAnswersRead
    /// Where the person last was, the service's own.
    let locationService: LocationService
    /// The weather source's forecast, the service's own.
    let forecastService: WeatherForecastService
    /// The clock the forecast's wait is timed on, the service's own.
    let clock: AnyClock<Duration>
    /// The time the risks are worked out for.
    let now: Date
    /// The calendar and time zone the person's days are counted in.
    let calendar: Calendar
    /// The public holidays where the person is, if the app knows them.
    let holidays: PublicHolidays?
    /// The timing of each read and build, in the device's log.
    let timing: StageTiming
    /// The gaps of the last partial read of the Health data, the service's own.
    let lastHealthReadGaps: LastHealthReadGaps
    /// The switches that let the app use the calendar, the Health data and the medications, as they
    /// stood when this pass began: what every model fitted from these reads is kept as fitted under.
    let dataUse: DataUse
    private var trainingEntries: Result<[PressureHistoryEntry], any Error>?
    private var trainingLoad: Result<CalendarLoad?, any Error>?
    private var trainingHealth: Result<HealthSamples?, any Error>?
    private var trainingWithoutHealth = false
    private var trainingMovement: Result<[ReceivedMovementHour]?, any Error>?
    private var trainingWithoutMovement = false
    private var recent: Result<TrainingExample?, any Error>?
    private var recentWithoutHealth = false
    private var recentWithoutMovement = false
    private var recentWithoutForecast = false
    private var matchExamples: Result<[TrainingExample], any Error>?
    private var recentEntries: Result<[PressureHistoryEntry], any Error>?
    /// The forecast read for the recent hours: `nil` before it is read, `.some(nil)` when it couldn't
    /// be.
    private var recentForecast: [PressureReading]??
    private var hunchHours: Result<HunchHours, any Error>?

    // The person's calendar and its region, taken as each risk is worked out, so with the
    // autoupdating calendar a move to another time zone or region counts from the next risk on.
    /// The reads of `history`, `calendarService`, `healthService`, `movementStore`, `negativeAnswers`
    /// and the forecast of `forecastService` at the place `locationService` last knew, waited for on
    /// `clock`, for the risks at `now`, the days counted in `calendar` and the holidays its locale's region keeps, if
    /// known, each read and build timed by `timing`, a partial Health read compared with
    /// `lastHealthReadGaps`, under the switches `dataUse` as the pass began; nothing is read until
    /// asked for.
    init(
        history: PressureHistoryStore,
        calendarService: CalendarService,
        healthService: HealthService,
        movementStore: MovementHourStore,
        negativeAnswers: NegativeAnswersRead,
        locationService: LocationService,
        forecastService: WeatherForecastService,
        clock: AnyClock<Duration>,
        now: Date,
        calendar: Calendar,
        timing: StageTiming,
        lastHealthReadGaps: LastHealthReadGaps,
        dataUse: DataUse
    ) {
        self.history = history
        self.calendarService = calendarService
        self.healthService = healthService
        self.movementStore = movementStore
        self.negativeAnswers = negativeAnswers
        self.locationService = locationService
        self.forecastService = forecastService
        self.clock = clock
        self.now = now
        self.calendar = calendar
        self.timing = timing
        self.lastHealthReadGaps = lastHealthReadGaps
        self.dataUse = dataUse
        holidays = PublicHolidays.known(in: calendar.locale ?? .autoupdatingCurrent)
    }

    /// The training set a model of `hours` is fitted to, labelled by the attacks of the own kind in
    /// `log`: the history of `hours` and the feature span before them, the calendar's load of their
    /// days, the Health data and the watch's movement of `hours` and the spans before them it looks
    /// back over, and `log`.
    mutating func trainingSet(hours: Range<Date>, log: PainLog) async throws -> TrainingSet {
        let entries = try await training(hours: hours)
        let calendarLoad = try await trainingCalendarLoad(hours: hours)
        let health = try await trainingHealthSamples(hours: hours) ?? HealthSamples()
        let movement = try await trainingMovementHours(hours: hours) ?? []
        let stage = timing.begin("Building the training set")
        defer { timing.end(stage) }
        return try TrainingSet(
            entries: entries,
            migraineStarts: log.ownAttackStarts,
            hours: hours,
            calendar: calendar,
            holidays: holidays,
            calendarLoad: calendarLoad,
            health: health,
            movement: movement,
            log: log
        )
    }

    /// Whether the models were fitted with the Health data, a kind of it or the doses left out, as
    /// they couldn't be read, other than as the last partial read did; such a model is not to be
    /// kept, so the next risk fits it again.
    var fittedWithoutHealth: Bool {
        trainingWithoutHealth
    }

    /// Whether the models were fitted without the watch's movement, as it couldn't be read; such a
    /// model is not to be kept, so the next risk fits it again.
    var fittedWithoutMovement: Bool {
        trainingWithoutMovement
    }

    // No known place isn't counted: the forecast can't be read until a located reading is stored,
    // which changes the history's revision and so works the risk out again anyway. A failed or slow
    // forecast, or Health that couldn't be read, may answer the next time with nothing else changed.
    /// Whether the recent example was built with the Health data, a kind of it or the doses (other
    /// than as the last partial read did), the watch's movement or the forecast left out, as any
    /// couldn't be read or the forecast didn't answer in time; a risk worked out from it is not to be
    /// given again, so the next one reads them again.
    var recentLeftOutAFailedRead: Bool {
        recentWithoutHealth || recentWithoutMovement || recentWithoutForecast
    }

    // No place known reads as no forecast here, unlike above: a prediction made without the hours
    // ahead would score the history alone, which the warning it may earn mustn't rest on. From the
    // hour of now, as the forecast's hours before it, read to fill a gap behind now, aren't ahead.
    /// Whether the recent example read the forecast's hours ahead: it was read, at a known place, and
    /// held an hour from the one holding now through ``forecastHorizon``.
    var predictsAhead: Bool {
        guard case .some(.some(let forecast)) = recentForecast else { return false }
        let hourOfNow = _MigraineRiskService.wholeHour(before: now)
        return forecast.contains { $0.timestamp >= hourOfNow }
    }

    /// The Health data a model of `hours` is fitted to, read once, or `nil` when it can't be read.
    private mutating func trainingHealthSamples(hours: Range<Date>) async throws -> HealthSamples? {
        if let trainingHealth { return try trainingHealth.get() }
        let read: Result<HealthSamples?, any Error>
        let stage = timing.begin("Reading Health for the fit")
        defer { timing.end(stage) }
        do {
            let health = try await Self.healthSamples(of: hours, from: healthService)
            trainingWithoutHealth = leavesOut(health)
            read = .success(health)
        } catch {
            read = .failure(error)
        }
        trainingHealth = read
        return try read.get()
    }

    /// The hours of movement a model of `hours` is fitted to, read once, or `nil` when they can't be
    /// read.
    private mutating func trainingMovementHours(hours: Range<Date>) async throws -> [ReceivedMovementHour]? {
        if let trainingMovement { return try trainingMovement.get() }
        let read: Result<[ReceivedMovementHour]?, any Error>
        do {
            let movement = try await Self.movementHours(of: hours, from: movementStore)
            trainingWithoutMovement = movement == nil
            read = .success(movement)
        } catch {
            read = .failure(error)
        }
        trainingMovement = read
        return try read.get()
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

    /// The history a model of `hours` is fitted to, the feature span before them and the day after
    /// them, which the last hours' features read what followed from, included.
    private mutating func training(hours: Range<Date>) async throws -> [PressureHistoryEntry] {
        if let trainingEntries { return try trainingEntries.get() }
        let span = DateInterval(
            start: hours.lowerBound.addingTimeInterval(-_MigraineRiskService.featureSpan),
            end: hours.upperBound.addingTimeInterval(TimeInterval(TrainingExample.LowAhead.hours) * 60 * 60)
        )
        let read: Result<[PressureHistoryEntry], any Error>
        let stage = timing.begin("Reading the year of history for the fit and the match")
        defer { timing.end(stage) }
        do {
            read = .success(try await history.entries(in: span).execute())
        } catch {
            read = .failure(error)
        }
        trainingEntries = read
        return try read.get()
    }

    /// The example of the newest whole hour in the three hours up to now with a weather reading, its
    /// hours ahead read from the forecast, or `nil` when none has one.
    mutating func recentExample() async throws -> TrainingExample? {
        if let recent { return try recent.get() }
        let read: Result<TrainingExample?, any Error>
        let stage = timing.begin("Reading the recent hours, the forecast and their example")
        defer { timing.end(stage) }
        do {
            let recent = try await recentHistory()
            let hours = now.addingTimeInterval(-_MigraineRiskService.freshness) ..< now.addingTimeInterval(1)
            let load = try await calendarService.load(in: Self.daysOf(hours), calendar: calendar).execute()
            let health = try await Self.healthSamples(of: hours, from: healthService)
            recentWithoutHealth = leavesOut(health)
            let movement = try await Self.movementHours(of: hours, from: movementStore)
            recentWithoutMovement = movement == nil
            let forecast = try await forecastAhead()
            recentWithoutForecast = forecast == nil
            let examples = try TrainingSet(
                entries: recent,
                migraineStarts: [],
                hours: hours,
                calendar: calendar,
                holidays: holidays,
                calendarLoad: load,
                health: health ?? HealthSamples(),
                forecast: forecast ?? [],
                movement: movement ?? []
            ).examples
            read = .success(examples.last)
        } catch {
            read = .failure(error)
        }
        self.recent = read
        return try read.get()
    }

    /// The history of the feature span up to now, read once.
    private mutating func recentHistory() async throws -> [PressureHistoryEntry] {
        if let recentEntries { return try recentEntries.get() }
        let read: Result<[PressureHistoryEntry], any Error>
        do {
            let span = DateInterval(start: now.addingTimeInterval(-_MigraineRiskService.featureSpan), end: now)
            read = .success(try await history.entries(in: span).execute())
        } catch {
            read = .failure(error)
        }
        recentEntries = read
        return try read.get()
    }

    /// The forecast from the newest weather reading of the recent history, or from now without one,
    /// read once: none when no place is known, `nil` when it couldn't be read or didn't answer in
    /// time.
    ///
    /// - Throws: `CancellationError` alone, when the read was cancelled, or the history's error when
    ///   the recent history can't be read.
    private mutating func forecastAhead() async throws -> [PressureReading]? {
        if let recentForecast { return recentForecast }
        let start = Self.forecastStart(after: try await recentHistory(), at: now)
        let forecast = try await forecast(from: start)
        recentForecast = .some(forecast)
        return forecast
    }

    // The day up to now rather than the three hours of the risk's example: a hunch on the air's
    // change over 12 hours reads the air's level 12 hours before, which only an example of that hour
    // holds. The weather alone, as a hunch reads nothing of the calendar, Health or the watch.
    /// The examples of the day up to now and the forecast's hours after them, which a hunch is read
    /// over, built once.
    mutating func hunchHoursAhead() async throws -> HunchHours {
        if let hunchHours { return try hunchHours.get() }
        let read: Result<HunchHours, any Error>
        do {
            let entries = try await recentHistory()
            let forecast = try await forecastAhead()
            let set = try TrainingSet(
                entries: entries,
                migraineStarts: [],
                hours: now.addingTimeInterval(-24 * 60 * 60) ..< now.addingTimeInterval(1),
                calendar: calendar,
                holidays: holidays,
                forecast: forecast ?? []
            )
            read = .success(HunchHours(examples: set.examples, forecastHours: set.forecastHours, forecastRead: forecast != nil))
        } catch {
            read = .failure(error)
        }
        hunchHours = read
        return try read.get()
    }

    /// The examples of `hours` from the whole hour before `loggingStart` on, with the weather alone,
    /// built once.
    private mutating func matchExamples(hours: Range<Date>, loggingStart: Date) async throws -> [TrainingExample] {
        if let matchExamples { return try matchExamples.get() }
        let read: Result<[TrainingExample], any Error>
        do {
            let entries = try await training(hours: hours)
            let stage = timing.begin("Building the match's examples")
            defer { timing.end(stage) }
            let first = min(max(hours.lowerBound, _MigraineRiskService.wholeHour(before: loggingStart)), hours.upperBound)
            read = .success(try TrainingSet(
                entries: entries,
                migraineStarts: [],
                hours: first ..< hours.upperBound,
                calendar: calendar,
                holidays: holidays
            ).examples)
        } catch {
            read = .failure(error)
        }
        matchExamples = read
        return try read.get()
    }
}

extension HistoryReads {
    // The weather alone, without the calendar, Health or the watch's movement, which a match never
    // reads: so working it out each time costs a build of the training set from the history the fit
    // reads, and no other read. From the logging's start, before which there is no ordinary day and no episode.
    /// How the weather around now compares with the windows of the episodes that started at
    /// `episodeStarts`, by the examples of `hours`, the span a model is fitted to, from
    /// `loggingStart` on.
    mutating func match(episodeStarts: [Date], hours: Range<Date>, loggingStart: Date) async throws -> MigraineMatch {
        guard let now = try await recentExample() else { return .cannotCompareYet }
        return MigraineMatch(
            examples: try await matchExamples(hours: hours, loggingStart: loggingStart),
            episodeStarts: episodeStarts,
            now: now,
            loggingStart: loggingStart,
            calendar: calendar
        )
    }

    /// The span the calendar is read in for `hours`: from their start to a day past their end, so
    /// the last hour has its next day.
    fileprivate static func daysOf(_ hours: Range<Date>) -> DateInterval {
        DateInterval(start: hours.lowerBound, end: max(hours.lowerBound, hours.upperBound.addingTimeInterval(24 * 60 * 60)))
    }
}
