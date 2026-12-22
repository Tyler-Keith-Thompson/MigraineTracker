import Afluent
import BarometerService
import Clocks
import DependencyInjection
import DesignSystem
import HealthService
import MigraineLog
import MigraineLogging
import PressureHistory
import PressureTimelineModule
import PressureUnits
import SwiftUI
import TriggerFeature
import WeatherHistory

/// The history screen: the air pressure over a period the person picks with each migraine marked,
/// how often it stood at each level, and every migraine the person has logged, newest first.
///
/// Four large buttons at the top pick the period: the past day, week or month, or all of the
/// history, a week to start with. Under them, two line charts, each with its own title and axes:
/// the weather source's sea-level pressure, then the phone barometer's pressure where the phone
/// was, from the readings it took while the app was open. On a device with no barometer, such as an
/// iPad, it holds the readings synced from the person's iPhone, named "Barometer, from your iPhone"
/// there, in the readout and on its histogram. Each line breaks where the history has a gap, with a
/// dashed upright line at the start of each entry logged in the period, which a full-width button
/// above the lines hides or shows again; they show to start with. Each kind of pain has its own
/// color, and once an entry marked isn't a migraine, its own symbol over each mark and a line of
/// the key under the lines; a log of migraines alone shows neither. VoiceOver reads each line as
/// one element: its name, its period, its range of pressures and how many of each kind it marks.
/// While the log can't be read, they mark nothing, the button is gone, and VoiceOver says so.
///
/// Once the log holds two kinds or more, large buttons under the period's pick which to show: "All
/// kinds", the first pick, or one kind alone, whose marks, entries in the readout and rows in the
/// list are then all the screen shows. The pick holds across periods while the screen shows, and
/// goes back to every kind when the last entry of its kind is deleted. While the log can't be read,
/// the buttons stay as it was last read, so the pick stays in view and can be changed.
///
/// A finger dragged along either line selects the moment under it on both, a solid upright line on
/// each, with a light haptic each time it moves into another moment and a stronger one for a moment
/// holding a migraine or a break in a line. A readout between the lines shows the moment in large
/// type: when it was, each source's pressure there and its change over the three hours before, and
/// any migraine that started in it. Lifting the finger keeps the moment until "Clear the time" or
/// another period. VoiceOver steps the moment with a swipe up or down on either line and reads it as
/// the line's value; each line also plays as an Audio Graph.
///
/// With a moment selected, the readout's "Add a migraine here" button, or a VoiceOver action on
/// either line, opens a panel under the readout that asks when the migraine started: at the
/// moment's start for a moment of an hour or less and at its middle for a longer one, moved a day,
/// an hour or five minutes at a time with large buttons, from the start of the period to now
/// (`BackdatedStart`). When a migraine is already logged within an hour of that time, the panel
/// says when, and still adds this one if asked. Once added, the migraine is marked on both lines
/// and listed at once, and the words under the readout say when it started, with Undo under them
/// for ten seconds, by the screen's own clock. It goes to Apple Health once Undo can no longer take
/// it back, as one logged on Home does (`MigraineLogging`), or, when the person leaves while Undo
/// shows, the next time History or Home appears, once the app may write there.
///
/// Under both lines, the heading "How often the pressure stood in each range" and two histograms,
/// each with its own title and axes: the weather's in hours, then the barometer's in minutes (an
/// hour summed up once 90 days old counts as the minutes it held a reading in, at its mean). A
/// source with no readings in the period says so in place of its line and has no histogram; with
/// neither, the heading goes too. VoiceOver reads each histogram as one element: its name, period,
/// range of pressures and the one it stood at most often. Pressures are in the person's unit, read
/// each time the screen appears; when the history can't be read, one sentence replaces the charts.
///
/// Under the charts, under the heading "Your log", each entry shows its kind ("Migraine", "Joint pain
/// in the knees"), beside its symbol once the log holds another kind than migraine, the day and the
/// time it started in large text, and what came before it once the person says ("Before it: poor
/// sleep, stress"), over a full-width "Add what came before it" button ("Edit what came before it"
/// once it has some), which opens the same toggles as Home's in the row and reads "Done" while they
/// show, and a full-width "Delete" button. A migraine added at a moment offers the toggles under the
/// words about it, as Home does; one set of toggles shows at a time.
/// The button asks "Delete this migraine?", naming the entry's kind, before it deletes anything;
/// once the person confirms, the migraine is removed from the log and the list is read again. A deletion the person
/// confirmed runs to the end even when they leave the screen meanwhile. Once removed from the log,
/// the migraine is removed from Apple Health too, after any earlier write there, without waiting: the
/// screen shows the log alone, and Health being refused, missing or failing changes nothing it says.
/// A migraine just added can't be deleted while it is still being saved; its button comes on once
/// the save ends. One added that the log couldn't delete is kept, and goes to Apple Health.
///
/// With nothing logged yet, the screen says how to log a migraine; when the log can't be read, or a
/// migraine couldn't be deleted, it says so in plain words.
public struct HistoryView: View {
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @ConstructorInjected(Container.healthService) private var healthService: HealthService
    @ConstructorInjected(Container.healthWriteQueue) private var healthQueue: SerialTaskQueue
    @ConstructorInjected(Container.unkeptMigraines) private var unkept: UnkeptMigraines
    @ConstructorInjected(Container.pressureHistoryStore) private var historyStore: PressureHistoryStore
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.temperatureUnitPreference) private var temperaturePreference: TemperatureUnitPreference
    // The screen's clock: how long Undo shows, and how long the forecast is waited for.
    @ConstructorInjected(Container.historyClock) private var undoClock: AnyClock<Duration>
    @ConstructorInjected(Container.weatherForecastService) private var forecastService: WeatherForecastService
    @ConstructorInjected(Container.barometerService) private var barometerService: BarometerService
    @State private var state = ViewState.loading
    // Apart from `state`: the charts and the list are read from two stores, either of which can
    // fail while the other shows, so one enum of both would need a case for every pair.
    @State private var pressure = PressureState.loading
    // An input to what the charts read rather than a state of their own; a week to start with, which
    // shows the weather's swings without a month's crowd of bars.
    @State private var period = HistoryPeriod.week
    // The person's choice while the screen shows rather than a state read from anywhere; the marks
    // show to start with, since where migraines fall is what the lines are for.
    @State private var showsMigraines = true
    // An input to what the charts, the readout and the list show, like the period; kept across periods
    // while the screen lives. Read through `shownFilter`, since the entries it picks can be deleted.
    @State private var filter = PainKindFilter.all
    // Apart from `state`: a deletion is asked about, runs and can fail over any list, so one enum of
    // both would need a case for every pair.
    @State private var deletion = Deletion.idle
    // Apart from `state` and `deletion`: a migraine is added, offered for Undo and kept over any list
    // and any deletion, so one enum of them all would need a case for every combination.
    @State private var addition = MigraineLogState.ready
    // The start the panel asks about, which shows while there is one; apart from `addition`, since
    // the panel can be opened again while Undo still shows for the migraine added before.
    @State private var backdate: BackdatedStart?
    // Apart from `addition`: the triggers change over an entry already kept, while its Undo shows and
    // after, and a change of them must not restart the wait Undo is keyed by.
    @State private var triggerEditing = TriggerEditing.closed
    // The name being typed for Other among the triggers, while its field shows.
    @State private var triggerNaming: TriggerPicker.Naming?
    // Requests to read the list again, for a save whose own read was cancelled; a count, so one made mid-read reads again.
    @State private var listReadRequests = 0
    // Where VoiceOver goes when the dialog closes: back to the Delete button it came from after
    // Cancel, and to the header after Delete, since that button goes with its row.
    @AccessibilityFocusState private var focus: Focus?
    // The gaps grow with the text; the side margin stays fixed, since a margin that grew would
    // squeeze the largest text sizes into a narrow column.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .largeTitle) private var sectionSpacing: CGFloat = 24
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 16
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    // Read here and handed to the views that write it, rather than read again in a child view, which
    // ViewInspector builds outside SwiftUI and can leave at the simulator's value.
    @Environment(\.deviceName) private var deviceName
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving its stores, services, preferences and clocks from the current container.
    public init() { }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Text("History")
                    .font(.largeTitleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                HistoryPeriodPicker(selection: $period)
                // As last read rather than as read now, so while the log can't be read the pick the words name
                // still shows, and can be changed.
                PainKindFilterPicker(categories: state.lastReadCategories, filter: $filter)
                PressureChartsSection(
                    pressure: pressure,
                    entries: state.knownEntries?.filter(shownFilter.includes),
                    loggedStarts: state.migraineStarts,
                    filter: shownFilter,
                    logHoldsOtherKinds: state.holdsOtherKinds,
                    showsMigraines: $showsMigraines,
                    scrub: scrub,
                    addMigraine: migraineAdder,
                    locale: locale,
                    calendar: calendar,
                    timeZone: timeZone,
                    barometerIsOnThisDevice: barometerService.isAvailable,
                    deviceName: deviceName
                ) {
                    adding.panel
                }
                // The list's own header, which VoiceOver goes to after a deletion, so it lands by the
                // list rather than back above the charts.
                Text("Your log")
                    .font(.titleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focus, equals: .header)
                if let entry = deletion.failed {
                    sentence("That \(entry.kind.name) wasn't deleted. Try again.")
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(margin)
            // The header above names the screen where it stands alone; this names it wherever a
            // navigation container hosts it.
            .navigationTitle("History")
        }
        .confirmationDialog(
            "Delete this \(deletion.confirming?.kind.name ?? "entry")?",
            isPresented: isConfirming,
            titleVisibility: .visible,
            presenting: deletion.confirming
        ) { entry in
            Button("Delete", role: .destructive) {
                // Undo's time running out, or the end of a removal Undo started, would keep the
                // migraine after this removes it, so let go of it. A save still running can't be let go
                // of this way, as its end is kept even when the screen doesn't show it, so the row's
                // Delete is off until the save ends (`deleteButton`).
                if addition.unkept?.id == entry.id {
                    addition = .ready
                }
                triggers.close(entry)
                deletion = .deleting(entry)
                focus = .header
            }
            Button("Cancel", role: .cancel) {
                deletion = .idle
                focus = .deleteButton(entry.id)
            }
        }
        // As Home does, Health gets here what it missed: a migraine whose Undo time the app closing
        // cut short, or one kept while Health had no access or a write to it failed.
        .task {
            HealthSync.catchUp(migraineLog: migraineLog, health: healthService, clock: clock, unkept: unkept, on: healthQueue)
            await load()
        }
        .task(id: period) {
            await loadPressure(over: period)
        }
        // The screen's own, so a request made once the screen is gone reads nothing.
        .task(id: listReadRequests) { if listReadRequests > 0 { await load() } }
        // Started by the confirmation through the state, so a second tap while it runs finds the
        // buttons off. The removal itself runs apart from this task (`remove`).
        .task(id: deletion) { await advance(from: deletion) }
        // Started by the panel's Add and by Undo through the state, as Home's button starts its own,
        // so a tap while the work runs finds the buttons off. A new state ends the last one's wait, so
        // Undo's time stops when it is tapped.
        .task(id: addition) { await adding.advance(from: addition) }
        // Started by a toggle through the editing, as Add starts the migraine's save.
        .task(id: triggerEditing) { await triggers.advance(from: triggerEditing) }
        // Undo goes with the screen, so the migraine it was offered for is kept and copied to Health
        // now, and the screen comes back without it.
        .onDisappear {
            addition = addition.leave(health: healthService, unkept: unkept, queue: healthQueue)
            triggers.closeAll()
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .loading:
            // The log is read in a moment; nothing to show meanwhile.
            EmptyView()
        case .empty:
            sentence("No migraines logged yet. Tap \"I have a migraine\" on Home when one starts.")
        case .entries(let entries):
            VStack(alignment: .leading, spacing: rowSpacing) {
                ForEach(entries.filter(shownFilter.includes)) { entry in
                    row(entry)
                }
            }
        case .failed:
            sentence(shownFilter.listUnknown(logHoldsOtherKinds: state.holdsOtherKinds))
        }
    }

    private func sentence(_ words: String) -> some View {
        Text(words)
            .font(.title2Regular)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ entry: MigraineEntry) -> some View {
        let dayAndTime = "\(entry.start.formatted(dates.day)) at \(entry.start.formatted(dates.timeOfDay))"
        return LoggedEntryRow {
            LoggedEntrySummary(
                entry: entry,
                day: dynamicTypeSize.isAccessibilitySize ? dates.shortDay : dates.day,
                timeOfDay: dates.timeOfDay,
                showsSymbol: state.holdsOtherKinds
            )
            triggers.button(for: entry, dayAndTime: dayAndTime, isUnsaved: addition.isSaving(entry))
            triggers.listed(entry)
            // Off while the migraine just added is still being saved (the list is read again before
            // the save ends, so it can show): the save's end is kept whether or not the screen shows
            // it, and its copy to Health could land after this deletion removed it there. VoiceOver
            // reads the buttons apart from their rows, so each says which entry it deletes, and,
            // while it's off for the save, why ("dimmed" alone wouldn't say).
            DeleteEntryButton(
                label: "Delete the \(entry.kind.name) of \(dayAndTime)",
                hint: addition.isSaving(entry) ? "It can be deleted once it's saved." : "",
                isOff: deletion.isDeleting || addition.isSaving(entry)
            ) {
                deletion = .confirming(entry)
            }
            .accessibilityFocused($focus, equals: .deleteButton(entry.id))
        }
    }

    /// The dialog shows while a deletion is asked about; dismissing it, by Cancel or a tap outside,
    /// asks no more. Delete has set the deletion running by then, which the dismissal leaves be.
    private var isConfirming: Binding<Bool> {
        Binding {
            deletion.confirming != nil
        } set: { isPresented in
            if !isPresented, let entry = deletion.confirming {
                deletion = .idle
                focus = .deleteButton(entry.id)
            }
        }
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

    // Up to now by the log's clock, which the migraines are dated by too. The charts keep showing the
    // last period's until the new one's are ready.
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
    /// Reads the forecast from `now` and draws it on the charts showing, when their period shows one
    /// and they still show.
    private func showForecast(from now: Date) async {
        guard case .loaded(let charts, _) = pressure, charts.period.forecastSpan != nil else { return }
        let forecast = await HistoryForecast.readings(at: charts.place, from: now, service: forecastService, clock: undoClock)
        guard !Task.isCancelled, case .loaded(let current, let selection) = pressure, current == charts else { return }
        pressure = .loaded(charts.showing(forecast: forecast), selection)
    }

    // The one place a selection changes after the charts load, which come with none.
    /// Moves the selection on the line charts by what the person did, over the moments they show.
    private func scrub(_ action: TimelineScrub.Action) {
        guard case .loaded(let charts, let selection) = pressure else { return }
        let starts = state.knownEntries?.filter(shownFilter.includes).map(\.start)
        pressure = .loaded(charts, selection.applying(action, over: charts.moments(migraines: starts)))
    }

    /// The filter the screen shows by: the person's pick while the log as last read holds its kind and another, else all.
    private var shownFilter: PainKindFilter {
        filter.resolved(among: state.lastReadCategories)
    }

    // Now by the log's clock, which the migraines are dated by, and the period's start as the charts
    // were read, so the panel's start reaches no further than the lines do.
    /// Opens the panel that asks when a migraine added at a moment started, or nil while one is being
    /// saved or removed or the charts aren't read.
    private var migraineAdder: ((PressureMoment) -> Void)? {
        guard !addition.isBusy, case .loaded(let charts, _) = pressure else { return nil }
        return { moment in backdate = BackdatedStart(in: moment.interval, notBefore: charts.interval.start, now: clock.now) }
    }

    /// Adding a migraine at a moment, with the screen's services and settings.
    private var adding: MigraineAddition {
        MigraineAddition(
            addition: $addition, backdate: $backdate, migraineStarts: state.migraineStarts,
            log: migraineLog, health: healthService, unkept: unkept, queue: healthQueue, undoClock: undoClock,
            reload: { await load() }, triggers: triggers, dates: dates
        )
    }

    /// What came before each entry, with the screen's log.
    private var triggers: TriggerEditor {
        TriggerEditor(
            editing: $triggerEditing, naming: $triggerNaming, log: migraineLog, reload: { await load() }, reloadLater: { listReadRequests += 1 }
        )
    }

    // The list is read again before the deletion's state changes, which would cancel this task.
    /// Runs the deletion the person confirmed, then reads the list again.
    private func advance(from deletion: Deletion) async {
        guard case .deleting(let entry) = deletion else { return }
        // Awaiting a task's value doesn't cancel it: when the screen goes away meanwhile, this waits
        // for the removal to finish and then writes nothing.
        let result = await Deletion.removing(entry, from: migraineLog, health: healthService, unkept: unkept, queue: healthQueue).value
        await load(removing: result == .idle ? entry : nil)
        guard !Task.isCancelled else { return }
        self.deletion = result
    }
}
