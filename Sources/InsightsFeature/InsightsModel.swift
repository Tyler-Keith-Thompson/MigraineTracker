import Afluent
import BarometerService
import CalendarService
import Clocks
import DependencyInjection
import Foundation
import HealthService
import Hunches
import InsightsModule
import MigraineLog
import MigraineRiskService
import Observation
import os
import PressureHistory
import PressureUnits
import SummaryWriting
import Telemetry
import TrainingSetModule
import WeatherHistory

// A class on Container rather than state of the screen's: the tab bar makes the screen again each
// time it is picked, and the insights took seconds to work out, so they are kept where the next
// screen finds them. Main actor, as the screen is: every change comes from its appearance or the
// refresh it starts, and the analysis itself runs off the main actor (KindInsights).
// A refresh runs in a task of its own, not the screen's, so leaving the tab doesn't stop it: it
// finishes into the model, and the next appearance shows it at once. Rejected: stopping it with the
// screen (the next appearance would start over and wait again), and keeping the insights for a
// fixed time (an entry logged would wait it out).
/// The insights screen's last answer, kept while the app runs, and the work that brings it up to
/// date.
///
/// Each time the screen appears it shows what the model holds at once, then compares what that was
/// worked out from (``InsightsInputs``: the log's and the history's revisions, the whole hour, the
/// units, the main kind, the calendar and Health access, and the switches that let the app use the
/// calendar, the Health data and the medications) with what holds now. When they are the
/// same nothing is read; when they differ, the answer shown stays while a new one is worked out, and
/// replaces it when it is done. A refresh that runs over ``updatingDelay`` says so under the title.
/// An answer that failed is always worked out again; a refresh that fails over insights already
/// shown leaves them showing, and the next appearance works them out again. So is an answer whose
/// hunches couldn't be read, or whose hunches went without a forecast that could have been read: it
/// shows, and the next appearance works it out again while it stays.
@MainActor
@Observable
public final class InsightsModel {
    nonisolated static let logger = Logger(subsystem: "InsightsFeature", category: "InsightsModel")
    // RemoteLogging never sends the category "OnDevice", at any level: a hunch kept or removed is
    // the person's.
    nonisolated static let onDeviceLogger = Logger(subsystem: "InsightsFeature", category: "OnDevice")

    /// A refresh under way: which one, what it works the insights out from, and its task.
    private struct Refresh {
        let number: Int
        let inputs: InsightsInputs
        let task: Task<Void, Never>
    }

    // Unsettled rather than failed: the insights show, as the hunches' part says it couldn't be read,
    // but nothing in the inputs would change for a store that comes back or a forecast that answers
    // the next time, so an answer kept as current would show the gap until the hour moved.
    /// What a refresh worked out: what the screen shows, and whether it is settled, every part read,
    /// so a screen made again with the same inputs can show it without working it out again.
    private struct WorkedOut {
        let state: InsightsView.ViewState
        let isSettled: Bool
    }

    /// What the screen shows.
    private(set) var state = InsightsView.ViewState.loading
    /// Whether a refresh of what shows has run longer than ``updatingDelay``.
    private(set) var isUpdating = false
    @ObservationIgnored private var shownInputs: InsightsInputs?
    @ObservationIgnored private var refresh: Refresh?
    /// How many refreshes were started, which numbers the next.
    @ObservationIgnored private var refreshesStarted = 0
    @ConstructorInjected(Container.migraineLogStore) @ObservationIgnored private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) @ObservationIgnored private var clock: WallClock
    @ConstructorInjected(Container.mainPainKindPreference) @ObservationIgnored private var mainKind: MainPainKindPreference
    @ConstructorInjected(Container.pressureHistoryStore) @ObservationIgnored private var historyStore: PressureHistoryStore
    @ConstructorInjected(Container.calendarService) @ObservationIgnored private var calendarService: CalendarService
    @ConstructorInjected(Container.healthService) @ObservationIgnored private var healthService: HealthService
    @ConstructorInjected(Container.calendarUsePreference) @ObservationIgnored private var calendarUse: CalendarUsePreference
    @ConstructorInjected(Container.healthUsePreference) @ObservationIgnored private var healthUse: HealthUsePreference
    @ConstructorInjected(Container.medicationUsePreference) @ObservationIgnored
    private var medicationUse: MedicationUsePreference
    @ConstructorInjected(Container.insightsCalendar) @ObservationIgnored private var calendar: Calendar
    @ConstructorInjected(Container.pressureUnitPreference) @ObservationIgnored private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.temperatureUnitPreference) @ObservationIgnored
    private var temperaturePreference: TemperatureUnitPreference
    @ConstructorInjected(Container.summaryWriter) @ObservationIgnored private var summaryWriter: SummaryWriter
    @ConstructorInjected(Container.insightsClock) @ObservationIgnored private var waitClock: AnyClock<Duration>
    @ConstructorInjected(Container.hunchStore) @ObservationIgnored var hunchStore: HunchStore
    @ConstructorInjected(Container.weatherForecastService) @ObservationIgnored private var forecastService: WeatherForecastService
    @ConstructorInjected(Container.hunchNotificationPreference) @ObservationIgnored
    var hunchNotification: HunchNotificationPreference

    // Two seconds: a refresh that ends sooner replaces what shows before a line about it would be
    // read, and one that runs longer is worth a word, so the person knows a change is coming.
    /// How long a refresh runs before the screen says it is updating.
    static let updatingDelay = Duration.seconds(2)

    /// The model, resolving the migraine log and its clock, the main kind of pain, the pressure
    /// history, the calendar service and calendar, the Health service, the switches that let the app
    /// use the calendar, the Health data and the medications, the pressure and temperature
    /// unit preferences, the summary writer, the insights clock, the hunches, the forecast and the
    /// hunch notification's preference from the current container.
    nonisolated public init() { }

    /// Brings the insights up to date for `locale`, as the screen appears: nothing when what shows
    /// was worked out from what holds now, else a refresh that replaces it when done.
    ///
    /// Returns once the refresh is started, which runs on whatever the screen does.
    ///
    /// - Parameter locale: The language and region the screen writes in.
    func appeared(locale: Locale) async {
        let now = clock.now
        let inputs = await inputs(at: now, locale: locale)
        // A screen that went away while the inputs were read starts nothing and stops nothing.
        guard !Task.isCancelled else { return }
        if inputs == shownInputs, case .insights = state {
            // What shows answers what holds now, so a refresh started for what held in between (a
            // unit changed and changed back) would replace it with an answer to what no longer holds.
            if let refresh {
                Self.logger.debug("What holds now is what shows, so the refresh for what held since is stopped")
                refresh.task.cancel()
                self.refresh = nil
                isUpdating = false
            } else {
                Self.logger.debug("Nothing the insights are worked out from changed, so they show as they were")
            }
            return
        }
        if let refresh, refresh.inputs == inputs {
            Self.logger.debug("The insights are already being worked out from what holds now")
            return
        }
        refresh?.task.cancel()
        refreshesStarted += 1
        let number = refreshesStarted
        let task = Task { [weak self] in
            guard let self else { return }
            await refreshing(number, from: inputs, at: now)
        }
        refresh = Refresh(number: number, inputs: inputs, task: task)
    }

    // Read before the stores, so a write that lands while they are read leaves an older revision
    // than the write's, and the next appearance reads again.
    /// What the insights at `now` in `locale` are worked out from.
    private func inputs(at now: Date, locale: Locale) async -> InsightsInputs {
        InsightsInputs(
            logRevision: migraineLog.revision,
            historyRevision: historyStore.revision,
            hunchRevision: hunchStore.revision,
            hour: Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600),
            units: InsightUnits(
                pressureUnit: unitPreference.unit,
                temperatureUnit: temperaturePreference.unit,
                locale: locale,
                calendar: calendar
            ),
            mainKind: mainKind.kind,
            calendarAccess: calendarService.access,
            healthAccess: try? await healthService.featureAccess().execute(),
            medicationAccess: try? await healthService.medicationAccess().execute(),
            usesCalendar: calendarUse.isOn,
            usesHealth: healthUse.isOn,
            usesMedications: medicationUse.isOn
        )
    }

    // Runs in a task of its own that outlives the screen, and may outlive a test's container, so it
    // must not resolve anything from Container: it uses only what the model injected when it was
    // made, which a resolution here would bypass for whatever container is current by then.
    // Numbered, so only the refresh still current writes: one cancelled for a newer refresh, or for
    // an answer already current, may still end, and must not replace what shows.
    /// Works the insights out from `inputs` at `now` and shows them, saying it is updating once it
    /// runs past ``updatingDelay`` over what shows; nothing once refresh `number` is no longer the
    /// current one. A failure, or a cancellation no one asked for, keeps insights already shown and
    /// shows the failure only over nothing.
    private func refreshing(_ number: Int, from inputs: InsightsInputs, at now: Date) async {
        let waitClock = waitClock
        let updating = Task { [weak self] in
            guard (try? await waitClock.sleep(for: Self.updatingDelay)) != nil else { return }
            self?.showUpdating(for: number)
        }
        let workedOut = await workingOut(from: inputs, at: now)
        updating.cancel()
        guard !Task.isCancelled, refresh?.number == number else { return }
        refresh = nil
        isUpdating = false
        if let workedOut, case .insights = workedOut.state {
            state = workedOut.state
            shownInputs = workedOut.isSettled ? inputs : nil
            if !workedOut.isSettled {
                Self.logger.notice("The hunches or their forecast couldn't be read, so the next appearance works the insights out again")
            }
        } else if case .insights = state {
            // A failure is never current: what shows stays, its inputs those it was worked out from,
            // so the next appearance tries again.
            Self.logger.notice("Working the insights out again failed, so the last ones still show")
        } else {
            state = .failed
            shownInputs = nil
        }
    }

    /// Works the insights out again for `locale`, as on an appearance, and waits for the refresh.
    func caughtUp(locale: Locale) async {
        await appeared(locale: locale)
        await refresh?.task.value
    }

    /// Each of `kinds` with its summary written in `units`, the writing timed by `timing`.
    private func summarized(_ kinds: [KindInsights], units: InsightUnits, timing: StageTiming) async -> [KindInsights] {
        let writing = timing.begin("Writing the summaries")
        defer { timing.end(writing) }
        var summarized: [KindInsights] = []
        for var kind in kinds {
            kind.summary = await summary(of: kind, units: units)
            summarized.append(kind)
        }
        return summarized
    }

    /// Says refresh `number` is running long, while it is the current one and there is an answer it
    /// will replace.
    private func showUpdating(for number: Int) {
        guard refresh?.number == number, state != .loading else { return }
        isUpdating = true
    }

    // Up to now by the log's clock, which the migraines are dated by too. The four reads start
    // together, as none needs another's answer; leaving on an error cancels the others.
    /// Reads the log, the history, the calendar's load and the Health data, and works out each
    /// kind's insights with their summaries, or `nil` when anything threw `CancellationError`.
    private func workingOut(from inputs: InsightsInputs, at now: Date) async -> WorkedOut? {
        let units = inputs.units
        let calendar = calendar
        let hours = now.addingTimeInterval(-InsightsView.analysisSpan) ..< now
        let read = DateInterval(start: hours.lowerBound.addingTimeInterval(-InsightsView.featureSpan), end: now)
        // Copied out of the model, so the reads that start beside it hold the services, not the model.
        let migraineLog = migraineLog
        let historyStore = historyStore
        let hunchStore = hunchStore
        let timing = StageTiming(subsystem: "InsightsFeature", category: "InsightsModel", clock: waitClock)
        let whole = timing.begin("Working out the insights")
        defer { timing.end(whole) }
        do {
            async let entries = timed("Reading the log for the insights", by: timing) {
                try await migraineLog.entries(in: DateInterval(start: .distantPast, end: now)).execute()
            }
            async let history = timed("Reading the history for the insights", by: timing) {
                try await historyStore.entries(in: read).execute()
            }
            async let load = calendarLoad(over: hours, calendar: calendar)
            async let health = healthSamples(over: hours)
            async let kept = Self.hunches(in: hunchStore)
            let shared = SharedData(calendarLoad: try await load, health: try await health)
            let logged = try await entries
            let readings = try await history
            let hunches = try await kept
            let forecast = await forecast(after: readings, at: now, for: hunches)
            let analysis = timing.begin("Analysing every kind and hunch")
            let worked = try await Analysis.analyzing(Analysis.Reads(
                entries: logged, history: readings, hours: hours, calendar: calendar,
                shared: shared, hunches: hunches ?? [], forecast: forecast ?? []
            ))
            timing.end(analysis)
            // With nothing logged, the kind the one-tap button logs says how many to log.
            let shown: [KindInsights] = worked.kinds.isEmpty
                ? [try .unlogged(inputs.mainKind, calendar: calendar, now: now)]
                : worked.kinds
            let summarized = await summarized(shown, units: units, timing: timing)
            let checked = hunches == nil ? HunchesShown.unreadable : .checked(worked.hunches, forecastRead: forecast != nil)
            // No place known is settled, as for the risk: only a located reading, which changes the
            // history's revision, could give one.
            let forecastSettled = forecast != nil || hunches?.isEmpty != false || readings.newestWeatherPlace == nil
            return WorkedOut(state: .insights(summarized, checked, units), isSettled: hunches != nil && forecastSettled)
        } catch is CancellationError {
            return nil
        } catch let error as MigraineLogError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            Self.logger.error("Reading the migraines failed: \(String(describing: error), privacy: .public)")
            return WorkedOut(state: .failed, isSettled: false)
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries nothing the phone recorded.
            Self.logger.error("Reading the pressure history failed: \(String(describing: error), privacy: .public)")
            return WorkedOut(state: .failed, isSettled: false)
        } catch {
            // The stores throw nothing else, but an error of unknown shape could carry a value.
            Self.logger.error("Reading for the insights failed: \(String(describing: error), privacy: .private)")
            return WorkedOut(state: .failed, isSettled: false)
        }
    }

    // The hunches add to the insights rather than making them, as the calendar does: when they can't
    // be read, the rest still shows, with a line that says so.
    /// The hunches kept, or `nil` when they can't be read.
    ///
    /// - Throws: `CancellationError` alone, when the read was cancelled.
    nonisolated private static func hunches(in store: HunchStore) async throws(CancellationError) -> [Hunch]? {
        do {
            return try await store.hunches().execute()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A HunchStoreError, payload-free, or nothing else.
            logger.notice("Reading the hunches failed, so the insights leave them out: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    // Read only for hunches to check: the patterns never read the forecast. At the newest weather
    // reading's place, which the fill read it at, as History reads its forecast.
    /// The forecast from `now` at the place of the newest weather reading in `history`, when there
    /// are `hunches` to check; `nil` when there are none or it can't be read.
    private func forecast(after history: [PressureHistoryEntry], at now: Date, for hunches: [Hunch]?) async -> [PressureReading]? {
        guard let hunches, !hunches.isEmpty else { return nil }
        return await InsightsForecast.readings(at: history.newestWeatherPlace, from: now, service: forecastService, clock: waitClock)
    }

    /// Runs `read`, timed as `stage` by `timing`.
    nonisolated private func timed<Value: Sendable>(
        _ stage: StaticString,
        by timing: StageTiming,
        _ read: @Sendable () async throws -> Value
    ) async throws -> Value {
        let begun = timing.begin(stage)
        defer { timing.end(begun) }
        return try await read()
    }

    // The writer only when there is something to say: the sentence that nothing was unusual is one
    // the template says as well as any writer could.
    /// What `kind`'s latest episodes had in common, in the writer's words; how many things were
    /// checked when none has weather around it and no rare event came before them; `nil` without an
    /// early look, or when its rare events say it.
    private func summary(of kind: KindInsights, units: InsightUnits) async -> String? {
        guard let look = kind.insights.earlyLook, let around = kind.insights.weatherAround else { return nil }
        let painKind = kind.category.kind
        if let draft = InsightsCopy.summaryDraft(around, kind: painKind, units: units) {
            return await summaryWriter.write(draft)
        }
        return look.signs.isEmpty ? InsightsCopy.nothingUnusual(checked: around.summary.checked, episodes: look.starts.count, kind: painKind) : nil
    }

    // The calendar adds to the insights rather than making them: when it can't be read, the rest
    // still shows, its two events left unchecked.
    /// The calendar's load of the days of `hours` and the day after, or `nil` when the person hasn't
    /// let the app read it or it can't be read.
    private func calendarLoad(over hours: Range<Date>, calendar: Calendar) async throws(CancellationError) -> CalendarLoad? {
        let days = DateInterval(start: hours.lowerBound, end: hours.upperBound.addingTimeInterval(24 * 60 * 60))
        do {
            return try await calendarService.load(in: days, calendar: calendar).execute()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Self.logger.notice("Reading the calendar failed, so the insights leave it out: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    // As the calendar: Health adds events to check rather than making the insights, so a read that
    // fails leaves them out. HealthService reads nothing until the person was asked in Settings, so
    // this never prompts.
    /// The Health data of `hours` and the span before them the training set reads back over, or none
    /// when it can't be read.
    private func healthSamples(over hours: Range<Date>) async throws(CancellationError) -> HealthSamples {
        let span = DateInterval(start: hours.lowerBound.addingTimeInterval(-TrainingSet.healthLookBack), end: hours.upperBound)
        do {
            return try await healthService.healthSamples(in: span).execute()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A HealthServiceError, payload-free, or nothing else.
            Self.logger.notice("Reading Health failed, so the insights leave it out: \(String(describing: error), privacy: .public)")
            return HealthSamples()
        }
    }
}

extension Container {
    // Cached: the model holds the last insights for every screen made after it, which is what makes
    // returning to the tab instant.
    /// The insights screen's last answer and the work that brings it up to date.
    public static let insightsModel = Factory(scope: .cached) { InsightsModel() }
}

extension [PressureHistoryEntry] {
    /// Where the newest weather reading among these was taken, or `nil` when it has no place or there
    /// is none.
    fileprivate var newestWeatherPlace: BarometerService::Coordinate? {
        compactMap { entry -> PressureReading? in
            guard case .reading(let reading) = entry, reading.source == .weather else { return nil }
            return reading
        }
        .max { $0.timestamp < $1.timestamp }?
        .location
    }
}
