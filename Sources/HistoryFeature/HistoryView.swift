import AllWeatherChart
import Afluent
import AirQualityHistory
import Announcements
import BarometerService
import Clocks
import DependencyInjection
import DesignSystem
import HealthService
import MigraineLog
import MigraineLogging
import OptionalFeatures
import PressureHistory
import PressureTimelineModule
import PressureUnits
import SwiftUI
import TriggerFeature
import WeatherHistory

/// The history screen: the air pressure and the weather over a period the person picks, one chart
/// at a time, with each migraine marked; how often the pressure stood at each level; and a row that
/// opens every entry the person has logged, newest first.
///
/// A segmented control at the top picks the period: the past day, week or month, or all of the
/// history, a week to start with. Once the log holds two kinds or more, a row of chips under it
/// picks which to show: "All kinds", the first pick, or one kind alone, whose marks, entries in the
/// callout and rows in the log are then all the screen shows. The pick holds across periods, and goes
/// back to every kind when the last entry of its kind is deleted. While the log can't be read, the chips stay.
///
/// Chips over the chart pick which one it draws (``HistorySeries``), the pressure to start with; the
/// pick holds across periods. While the person tries it, "All weather", first in the row, is the one to
/// start with: the weather's four and, when they share them in Health, the person's sleep and heart rate
/// variability over each other in one plot (``AllWeatherPanel``). On a device with no barometer, such as an iPad, the
/// barometer's chart holds the readings synced from the person's iPhone, and its chip shows only while
/// the period holds some. Each line breaks where the history has a gap, over a fill fading to clear, with
/// a dashed upright line at the start of each entry logged in the period, which a button under the chart
/// hides, in its kind's color and, once an entry marked isn't a migraine, with a symbol over it and a key under
/// the chart. Over Day and Week every line but the barometer's goes on dashed as the forecast.
///
/// A header over the chart shows its title and, in large type, its newest value. A finger dragged
/// along the chart selects the moment under it, a solid upright line, with a light haptic at each new
/// moment and a stronger one at a moment holding a migraine or a break in a line, and the header shows
/// that moment's time and value. A callout over the plot, on the half away from the finger, shows the
/// same, a pressure's change over the three hours before and any migraine that started then, moving
/// nothing on the screen. Lifting the finger holds the moment and the callout, which then offers × to
/// clear it, "All readings" for every other series' value there, and "Add a migraine here", until ×, another
/// period or another chart; a tap elsewhere on the chart moves it there. VoiceOver steps the moment with a swipe
/// up or down on the chart and reads it as the chart's value; the chart also plays as an Audio Graph.
///
/// With a moment held, the callout's "Add a migraine here" button, or a VoiceOver action on the
/// chart, adds the person's main kind of pain there at once (``MigraineAddition``): marked and
/// counted as soon as it is saved, a callout in the moment's callout's place says so, with Undo for
/// ten seconds and Change time, which opens a sheet with a wheel of the day, hour and minute. Where
/// the start isn't the moment's own, the button says it: "Add a migraine at 8:00 PM".
///
/// Under the chart, "Time at each pressure", closed until opened, holds a histogram of each source in
/// horizontal bars (``PressureHistogramPanel``). A series with no readings in the period says so in
/// place of its line, and a source with none has no histogram. Pressures are in the person's unit;
/// when the history can't be read, one sentence replaces the charts.
///
/// Last, a row "Your log (3)" opens the log on a screen of its own (``HistoryLog``), where each entry
/// can be changed and, after asking, deleted, from Apple Health too. Either runs to the end even when the
/// person goes back meanwhile, and the app's card tells of a deletion that fails once they left the screen.
/// Under it, "Add a past migraine" opens the same sheet for any time up to now; Save adds it the same
/// way, its callout, Undo, Change time and toggles under the button.
public struct HistoryView: View {
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @ConstructorInjected(Container.healthService) private var healthService: HealthService
    @ConstructorInjected(Container.healthWriteQueue) private var healthQueue: SerialTaskQueue
    @ConstructorInjected(Container.unkeptMigraines) private var unkept: UnkeptMigraines
    @ConstructorInjected(Container.pendingHealthRemovals) private var removals: PendingHealthRemovals
    private var records: HealthSyncRecords { HealthSyncRecords(unkept: unkept, removals: removals) }
    @ConstructorInjected(Container.lostMigraines) private var lost: LostMigraines
    @ConstructorInjected(Container.pressureHistoryStore) private var historyStore: PressureHistoryStore
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.temperatureUnitPreference) private var temperaturePreference: TemperatureUnitPreference
    // The screen's clock: how long Undo shows, and how long each forecast is waited for.
    @ConstructorInjected(Container.historyClock) private var undoClock: AnyClock<Duration>
    @ConstructorInjected(Container.weatherForecastService) private var forecastService: WeatherForecastService
    @ConstructorInjected(Container.airQualityForecastService) private var airQualityForecastService: AirQualityForecastService
    @ConstructorInjected(Container.barometerService) private var barometerService: BarometerService
    // The kind "Add a migraine here" adds, as Home's one-tap button logs it.
    @ConstructorInjected(Container.mainPainKindPreference) private var mainKindPreference: MainPainKindPreference
    @ConstructorInjected(Container.announcementService) private var announcements: AnnouncementService
    @State private var state = ViewState.loading
    // Apart from `state`: the charts and the list are read from two stores, either of which can
    // fail while the other shows, so one enum of both would need a case for every pair.
    @State private var pressure = PressureState.loading
    @State private var health: HistoryHealth? // Apart from `pressure`, whose charts show without it.
    // An input to what the charts read; a week shows the weather's swings without a month's crowd of bars.
    @State private var period = HistoryPeriod.week
    // The person's choice while the screen shows rather than a state read from anywhere; the marks
    // show to start with, since where migraines fall is what the lines are for.
    @State private var showsMigraines = true
    // An input to what the charts, the callout and the list show, like the period; kept across periods
    // while the screen lives. Read through `shownFilter`, since the entries it picks can be deleted.
    @State private var filter = PainKindFilter.all
    // Apart from `state`: a deletion runs and can fail over any list, so one enum of both would need
    // a case for every pair. The question before it is apart from both, for HistoryLog's reason.
    @State private var deletion = Deletion.idle
    @State private var asking: MigraineEntry?
    // Apart from `state` and `deletion`: a migraine is added, offered for Undo and kept over any list
    // and any deletion, so one enum of them all would need a case for every combination.
    @State private var addition = MigraineLogState.ready
    // The migraine added's start, the range Change time moves it in and where it came from, which `addition` lacks.
    @State private var added: AddedMigraine?
    // Apart from `addition`, so a change of start doesn't restart Undo's wait until it lands.
    @State private var startChange = StartChange.closed
    // Apart from `addition`: the triggers change over an entry already kept, while its Undo shows and
    // after, and a change of them must not restart the wait Undo is keyed by.
    @State private var triggerEditing = TriggerEditing.closed
    // Apart from `deletion` and `triggerEditing`, for theirs: a change of an entry's start or kind
    // runs over any list, and its sheet over the log.
    @State private var entryChange = EntryChange.closed
    // An input to which chart shows, like the period, and kept across periods.
    @State private var series: HistorySeries
    @State private var forwardSeries: OverlaidSeries? // Kept across periods too, which show the same series.
    @State private var showsHistograms = false // Closed to start with, as the bars drop the time.
    // Kept as the moment moves, for one who reads them moment after moment; closed to start with, so the callout stays small.
    @State private var showsAllReadings = false
    // Apart from `pressure`'s selection, which the add leaves: whether the moment's callout shows,
    // false once its add puts the migraine added's in its place, until the selection moves.
    @State private var showsCallout = true
    @State private var showsLog = false // On its screen over this one.
    // The name being typed for Other among the triggers, while its field shows.
    @State private var triggerNaming: TriggerPicker.Naming?
    // Requests to read the list again, for a save whose own read was cancelled; a count, so one made mid-read reads again.
    @State private var listReadRequests = 0
    // The gaps grow with the text; the side margin stays fixed (Spacing.margin).
    @ScaledSpacing(.betweenSections) private var sectionSpacing
    @ScaledSpacing(.betweenItems) private var itemSpacing
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    // Read here and handed to the views that write it, rather than read again in a child view, which
    // ViewInspector builds outside SwiftUI and can leave at the simulator's value.
    @Environment(\.deviceName) private var deviceName
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()
    let optionalFeatures: Set<OptionalFeature> // Internal, so the app's first view's tests read what it hands over.

    // Handed in rather than read here: they change only in Settings, which never shows beside this
    // screen, so no chart comes or goes under the person's finger.
    /// The screen, resolving its stores, services, preferences and clocks from the current container.
    ///
    /// - Parameter optionalFeatures: The features the person turned on; none by default.
    public init(optionalFeatures: Set<OptionalFeature> = []) {
        self.optionalFeatures = optionalFeatures
        _series = State(initialValue: .first(with: optionalFeatures))
    }

    public var body: some View {
        NavigationStack { // Its own, as no screen around it gives one, for the log it pushes.
            ScrollView {
                VStack(alignment: .leading, spacing: sectionSpacing) {
                    Text("History")
                        .font(.screenTitle)
                        .foregroundStyle(Color.ink)
                        .accessibilityAddTraits(.isHeader)
                    // The controls, the chart and the log's row span the width between the margins in a
                    // regular width too, so their trailing ends meet the margin; only sentences keep
                    // to the readable width.
                    VStack(alignment: .leading, spacing: itemSpacing) {
                        HistoryPeriodPicker(selection: $period)
                        // As last read rather than as read now, so while the log can't be read the pick
                        // the words name still shows, and can be changed.
                        PainKindFilterPicker(categories: state.lastReadCategories, filter: $filter)
                    }
                    PressureChartsSection(
                        pressure: pressure,
                        health: health,
                        entries: state.knownEntries?.filter(shownFilter.includes),
                        loggedStarts: state.migraineStarts,
                        filter: shownFilter,
                        logHoldsOtherKinds: state.holdsOtherKinds,
                        showsMigraines: $showsMigraines,
                        series: $series,
                        forwardSeries: $forwardSeries,
                        showsHistograms: $showsHistograms,
                        showsAllReadings: $showsAllReadings,
                        showsCallout: showsCallout,
                        added: adding.callout(from: .chartMoment) {
                            showsCallout = true
                            scrub(.clear)
                        },
                        scrub: scrub, selection: $pressure.selection(moving: scrub),
                        addMigraine: migraineAdder,
                        locale: locale,
                        calendar: calendar,
                        timeZone: timeZone,
                        barometerIsOnThisDevice: barometerService.isAvailable,
                        deviceName: deviceName,
                        optionalFeatures: optionalFeatures
                    ) {
                        adding.panel(for: .chartMoment)
                    }
                    // Over the rows after it, so a held moment's callout that grows past the chart
                    // covers them rather than showing through.
                    .zIndex(1)
                    VStack(alignment: .leading, spacing: itemSpacing) {
                        // As wide as the chart and the histograms' heading over it, so the chevrons line up.
                        YourLogRow(count: state.knownEntries?.filter(shownFilter.includes).count, deletionFailure: deletion.failureWords) {
                            notes.putAwayConfirmations()
                            showsLog = true
                        }
                        PastMigraineSection(
                            callout: showsCallout ? nil : adding.callout(from: .dateAndTime) { showsCallout = true },
                            canAdd: adding.canAdd,
                            open: adding.openPastMigraine
                        ) {
                            adding.panel(for: .dateAndTime)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.margin)
            }
            .background(Color.surface)
            // The title above stands for the bar's, which shows on the log to take the person back.
            .navigationTitle("History")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showsLog) {
                HistoryLog(
                    state: $state, filter: $filter, asking: $asking, deletion: $deletion, addition: $addition,
                    triggers: triggers, changes: changes, dates: dates
                )
            }
        }
        .tint(Color.front) // The pushed log's back button is the stack's own, which would take the system's tint.
        // On the stack rather than the screen in it, whose appearance ends as the log is pushed over it, so all of these run on while it shows.
        // As on Home, Health gets here what it missed: a migraine whose Undo time the app closing cut short, or a write that failed.
        .task {
            HealthSync.catchUp(migraineLog: migraineLog, health: healthService, clock: clock, records: records, on: healthQueue)
            await load()
        }
        .task(id: period) {
            await loadPressure(over: period)
        }
        .readingHealth(
            pressure.healthRequest(for: series, starts: state.migraineStarts, calendar: calendar, timeZone: timeZone),
            into: $health, service: healthService, clock: undoClock
        )
        // A moment is a place on one chart, so another starts with none rather than a callout over a line it may not have.
        .onChange(of: series) {
            scrub(.clear)
        }
        // The screen's own, so a request made once the screen is gone reads nothing.
        .task(id: listReadRequests) { if listReadRequests > 0 { await load() } }
        // An entry lost on another screen and saved since (RootView's card) joins the list, and one removed since leaves it.
        .onChange(of: lost.changeCount) { listReadRequests += 1 }
        // Started by the log's Delete through the state, which turns the buttons off; the removal runs apart (`Deletion.removing`).
        .task(id: deletion) { await advance(from: deletion) }
        // Started by the callout's add and by Undo through the state, as Home's button starts its
        // own. A new state ends the last one's wait, so Undo's time stops when it is tapped.
        .task(id: addition) { await adding.advance(from: addition) }
        // Started by the sheet's Save through the state.
        .task(id: startChange) { await adding.advance(from: startChange) }
        .sheet(isPresented: adding.sheetIsPresented) {
            adding.sheet
        }
        .sensoryFeedback(.success, trigger: addition, condition: MigraineAddition.saved(from:to:))
        // Started by a toggle through the editing, as Add starts the migraine's save.
        .task(id: triggerEditing) { await triggers.advance(from: triggerEditing) }
        // Started by a sheet's Save or a kind picked through the change, which the log shows.
        .task(id: entryChange) { await changes.advance(from: entryChange) }
        // Undo goes with the screen: its migraine is kept and copied to Health now, and the screen comes back without it.
        // A deletion under way runs on; coming back to it would start it, and tell of it, a second time.
        .onDisappear {
            if deletion.isDeleting { deletion = .idle }
            addition = addition.leave(health: healthService, records: records, queue: healthQueue)
            triggers.closeAll()
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    /// How the screen writes when an entry started, in its locale, calendar and time zone.
    private var dates: EntryDateStyles {
        EntryDateStyles(locale: locale, calendar: calendar, timeZone: timeZone)
    }

    /// Reads the log again and shows what it holds, or that it failed, unless the screen has gone meanwhile.
    private func load(removing removed: MigraineEntry? = nil) async {
        let newState = await ViewState.reading(migraineLog, upTo: clock.now, after: state, removing: removed)
        guard let newState, !Task.isCancelled else { return }
        state = newState
    }

    // Up to now by the log's clock, which dates the migraines too. The last period's charts show until the new one's are ready.
    /// Reads the entries of `period` from the history and charts them in the person's units, then,
    /// for a period that shows one, the forecast.
    private func loadPressure(over period: HistoryPeriod) async {
        let interval = period.interval(endingAt: clock.now, in: calendar)
        let newState = await PressureState.reading(
            period,
            in: interval,
            from: historyStore,
            unit: unitPreference.unit,
            temperatureUnit: temperaturePreference.unit
        )
        guard let newState, !Task.isCancelled else { return }
        pressure = newState
        await showForecast(from: interval.end)
    }

    // After the charts rather than with them, so the history shows at once and a slow forecast holds
    // nothing back; a moment selected meanwhile stays. Never kept in the history, which holds what
    // was, not what may be.
    // The air quality's read beside the weather's, each within its own timeout. The weather's lines
    // are drawn as soon as its forecast comes, and the air's added once it comes too, on the
    // weather's hours or, when the weather's read failed, on its own; so a failed or late read leaves
    // only its own charts without their forecast, and holds back nothing else.
    /// Reads the forecast and the air quality forecast from `now` and draws them on the charts
    /// showing, when their period shows one and they still show.
    private func showForecast(from now: Date) async {
        guard case .loaded(let charts, _) = pressure, charts.period.forecastSpan != nil else { return }
        let weatherService = forecastService
        let airService = airQualityForecastService
        let clock = undoClock
        async let airQuality = HistoryForecast.airQuality(at: charts.place, from: now, service: airService, clock: clock)
        let forecast = await HistoryForecast.readings(at: charts.place, from: now, service: weatherService, clock: clock)
        guard !Task.isCancelled, case .loaded(let current, let selection) = pressure, current == charts else { return }
        let withWeather = charts.showing(forecast: forecast, airQuality: [])
        pressure = .loaded(withWeather, selection)
        let air = await airQuality
        guard !air.isEmpty, !Task.isCancelled, case .loaded(let latest, let latestSelection) = pressure, latest == withWeather else { return }
        pressure = .loaded(charts.showing(forecast: forecast, airQuality: air), latestSelection)
    }

    // The one place a selection changes after the charts load, which come with none.
    /// Moves the selection on the line charts by what the person did, over the moments they show.
    private func scrub(_ action: TimelineScrub.Action) {
        guard case .loaded(let charts, let selection) = pressure else { return }
        showsCallout = true
        let starts = state.knownEntries?.filter(shownFilter.includes).map(\.start)
        pressure = .loaded(charts, selection.applying(action, over: charts.moments(migraines: starts)))
    }

    /// The filter the screen shows by: the person's pick while the log as last read holds its kind and another, else all.
    private var shownFilter: PainKindFilter {
        filter.resolved(among: state.lastReadCategories)
    }

    // The period's start as the charts were read, so the start reaches no further than the lines do.
    /// Adds a migraine at a moment, or nil while none can be added or the charts aren't read.
    private var migraineAdder: MomentAdder? {
        guard adding.canAdd, case .loaded(let charts, _) = pressure else { return nil }
        // One addition, and so one `now`, for the words and the add, so a tap logs the start shown.
        let adding = adding
        return MomentAdder(
            start: { adding.backdate(at: $0, notBefore: charts.interval.start).start },
            add: { adding.add(at: $0, notBefore: charts.interval.start) },
            dates: dates
        )
    }

    /// Adding a migraine at a moment, with the screen's services and settings.
    private var adding: MigraineAddition {
        MigraineAddition(
            addition: $addition, added: $added, showsCallout: $showsCallout, showsLog: $showsLog,
            startChange: $startChange, entries: state.knownEntries, kind: mainKindPreference.kind, now: clock.now,
            log: migraineLog, health: healthService, records: records, lost: lost, queue: healthQueue, undoClock: undoClock,
            reload: { await load() }, triggers: triggers, dates: dates, announcements: announcements
        )
    }

    /// What came before each entry, with the screen's log.
    private var triggers: TriggerEditor {
        TriggerEditor(
            editing: $triggerEditing, naming: $triggerNaming, log: migraineLog, reload: { await load() }, reloadLater: { listReadRequests += 1 },
            notes: notes, announcements: announcements
        )
    }

    /// What the log says of the last action in it.
    private var notes: LogNotes { LogNotes(change: $entryChange, deletion: $deletion, editing: $triggerEditing) }

    /// Changing when an entry started and its kind, with the screen's log and services.
    private var changes: EntryEditor {
        EntryEditor(
            change: $entryChange, addition: $addition, log: migraineLog, health: healthService, records: records, lost: lost, queue: healthQueue,
            now: clock.now, reload: { await load() }, triggers: triggers, dates: dates, announcements: announcements
        )
    }

    // The list is read again before the deletion's state changes, which would cancel this task.
    /// Runs the deletion the person confirmed, then reads the list again and says what it ended in.
    private func advance(from deletion: Deletion) async {
        guard deletion.isDeleting else { return }
        let result = await deletion.ending(from: migraineLog, health: healthService, records: records, lost: lost, queue: healthQueue)
        await load(removing: result.deleted)
        guard !Task.isCancelled, self.deletion == deletion else {
            return result.abandon(health: healthService, records: records, lost: lost, queue: healthQueue)
        }
        notes.putAwayConfirmations()
        self.deletion = result
        if let words = result.words(dates) { announcements.announce(words) }
    }
}
