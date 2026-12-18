import Afluent
import BarometerService
import Clocks
import DependencyInjection
import DesignSystem
import HealthService
import MigraineLog
import MigraineLogging
import os
import PressureHistory
import PressureTimelineModule
import PressureUnits
import SwiftUI

/// The history screen: the air pressure over a period the person picks with each migraine marked,
/// how often it stood at each level, and every migraine the person has logged, newest first.
///
/// Four large buttons at the top pick the period: the past day, week or month, or all of the
/// history, a week to start with. Under them, two line charts, each with its own title and axes: the
/// weather source's sea-level pressure, then the phone barometer's pressure where the phone was,
/// from the readings it took while the app was open. Each line breaks where the history has a gap,
/// with a dashed upright line at the start of each migraine logged in the period, which a
/// full-width button above the lines hides or shows again; they show to start with. VoiceOver reads
/// each line as one element: its name, its period, its range of pressures and how many migraines it
/// marks. While the log can't be read, they mark nothing, the button is gone, and VoiceOver says so.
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
/// Under the charts, each migraine shows the day and the time it started in large text, over a
/// full-width "Delete" button. The button asks "Delete this migraine?" before it deletes anything; once the person
/// confirms, the migraine is removed from the log and the list is read again. A deletion the person
/// confirmed runs to the end even when they leave the screen meanwhile. Once removed from the log,
/// the migraine is removed from Apple Health too, after any earlier write there, without waiting: the
/// screen shows the log alone, and Health being refused, missing or failing changes nothing it says.
/// A migraine just added can't be deleted while it is still being saved; its button comes on once
/// the save ends. One added that the log couldn't delete is kept, and goes to Apple Health.
///
/// With nothing logged yet, the screen says how to log a migraine; when the log can't be read, or a
/// migraine couldn't be deleted, it says so in plain words.
public struct HistoryView: View {
    nonisolated private static let logger = Logger(subsystem: "HistoryFeature", category: "HistoryView")
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @ConstructorInjected(Container.healthService) private var healthService: HealthService
    @ConstructorInjected(Container.healthWriteQueue) private var healthQueue: SerialTaskQueue
    @ConstructorInjected(Container.unkeptMigraines) private var unkept: UnkeptMigraines
    @ConstructorInjected(Container.pressureHistoryStore) private var historyStore: PressureHistoryStore
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.temperatureUnitPreference) private var temperaturePreference: TemperatureUnitPreference
    @ConstructorInjected(Container.historyClock) private var undoClock: AnyClock<Duration>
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
    // Apart from `state`: a deletion is asked about, runs and can fail over any list, so one enum of
    // both would need a case for every pair.
    @State private var deletion = Deletion.idle
    // Apart from `state` and `deletion`: a migraine is added, offered for Undo and kept over any list
    // and any deletion, so one enum of them all would need a case for every combination.
    @State private var addition = MigraineLogState.ready
    // The start the panel asks about, which shows while there is one; apart from `addition`, since
    // the panel can be opened again while Undo still shows for the migraine added before.
    @State private var backdate: BackdatedStart?
    // Where VoiceOver goes when the dialog closes: back to the Delete button it came from after
    // Cancel, and to the header after Delete, since that button goes with its row.
    @AccessibilityFocusState private var focus: Focus?
    // The gaps and the buttons' height grow with the text; the side margin and the rows' padding
    // stay fixed, since padding that grew would squeeze the largest text sizes into a narrow column.
    private let margin: CGFloat = 24
    private let rowPadding: CGFloat = 16
    @ScaledMetric(relativeTo: .largeTitle) private var sectionSpacing: CGFloat = 24
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var lineSpacing: CGFloat = 4
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving the migraine log and its clock, the Health service and queue, the record
    /// of migraines not kept yet, the pressure history, the pressure and temperature unit preferences
    /// and the history clock from the current container.
    public init() { }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Text("History")
                    .font(.largeTitleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                HistoryPeriodPicker(selection: $period)
                PressureChartsSection(
                    pressure: pressure,
                    migraineStarts: state.migraineStarts,
                    showsMigraines: $showsMigraines,
                    scrub: scrub,
                    addMigraine: migraineAdder
                ) {
                    adding.panel
                }
                // The list's own header, which VoiceOver goes to after a deletion, so it lands by the
                // list rather than back above the charts.
                Text("Migraines")
                    .font(.titleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focus, equals: .header)
                if deletion == .failed {
                    sentence("That migraine wasn't deleted. Try again.")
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
            "Delete this migraine?",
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
        // Started by the confirmation through the state, so a second tap while it runs finds the
        // buttons off. The removal itself runs apart from this task (`remove`).
        .task(id: deletion) { await advance(from: deletion) }
        // Started by the panel's Add and by Undo through the state, as Home's button starts its own,
        // so a tap while the work runs finds the buttons off. A new state ends the last one's wait, so
        // Undo's time stops when it is tapped.
        .task(id: addition) { await adding.advance(from: addition) }
        // Undo goes with the screen, so the migraine it was offered for is kept and copied to Health
        // now, and the screen comes back without it.
        .onDisappear { addition = addition.leave(health: healthService, unkept: unkept, queue: healthQueue) }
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
                ForEach(entries) { entry in
                    row(entry)
                }
            }
        case .failed:
            sentence("Your migraines can't be shown right now. Try again later.")
        }
    }

    private func sentence(_ words: String) -> some View {
        Text(words)
            .font(.title2Regular)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ entry: MigraineEntry) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return VStack(alignment: .leading, spacing: rowSpacing) {
            VStack(alignment: .leading, spacing: lineSpacing) {
                Text(entry.start.formatted(dynamicTypeSize.isAccessibilitySize ? shortDay : day))
                    .font(.title2Bold)
                    .foregroundStyle(Color.textPrimary)
                Text(entry.start.formatted(timeOfDay))
                    .font(.title2Regular)
                    .foregroundStyle(Color.textPrimary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            deleteButton(entry)
        }
        .padding(rowPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            shape.strokeBorder(Color.textSecondary, lineWidth: 1)
        }
    }

    // A button of its own on every row rather than a swipe, which a person who doesn't know the
    // gesture would never find; outlined rather than filled, so a list of them doesn't shout.
    private func deleteButton(_ entry: MigraineEntry) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button {
            deletion = .confirming(entry)
        } label: {
            Text("Delete")
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .foregroundStyle(Color.actionDestructive)
                .overlay {
                    shape.strokeBorder(Color.actionDestructive, lineWidth: 2)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        // Off while the migraine just added is still being saved (the list is read again before the
        // save ends, so it can show): the save's end is kept whether or not the screen shows it, and
        // its copy to Health could land after this deletion removed it there.
        .disabled(deletion.isDeleting || addition.isSaving(entry))
        // VoiceOver reads the buttons apart from their rows, so each says which migraine it deletes,
        // and, while it's off for the save, why ("dimmed" alone wouldn't say).
        .accessibilityLabel("Delete the migraine of \(entry.start.formatted(day)) at \(entry.start.formatted(timeOfDay))")
        .accessibilityHint(addition.isSaving(entry) ? "It can be deleted once it's saved." : "")
        .accessibilityIdentifier("deleteMigraine")
        .accessibilityFocused($focus, equals: .deleteButton(entry.id))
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

    /// The day a migraine started on, in the screen's locale, calendar and time zone.
    private var day: Date.FormatStyle {
        Date.FormatStyle(date: .complete, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
    }

    // At the accessibility sizes the day's full name and month's run past the width of the row and
    // break inside a word; abbreviated, they wrap between words. VoiceOver reads the full ones.
    /// The day a migraine started on, abbreviated, in the screen's locale, calendar and time zone.
    private var shortDay: Date.FormatStyle {
        Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
            .weekday(.abbreviated)
    }

    /// The time of day a migraine started at, in the screen's locale, calendar and time zone.
    private var timeOfDay: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
    }

    // Up to now by the log's clock, which is never before the year 1, so the interval's end is never
    // before its start.
    private func load() async {
        let interval = DateInterval(start: .distantPast, end: clock.now)
        let newState: ViewState
        do {
            let entries = try await migraineLog.entries(in: interval).execute()
            newState = entries.isEmpty ? .empty : .entries(entries.reversed())
        } catch is CancellationError {
            return
        } catch let error as MigraineLogError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            Self.logger.error("Reading the migraines failed: \(String(describing: error), privacy: .public)")
            newState = .failed
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            Self.logger.error("Reading the migraines failed: \(String(describing: error), privacy: .private)")
            newState = .failed
        }
        guard !Task.isCancelled else { return }
        state = newState
    }

    // Up to now by the log's clock, which the migraines are dated by too. The charts keep showing the
    // last period's until the new one's are ready.
    /// Reads the entries of `period` from the history and charts them in the person's units.
    private func loadPressure(over period: HistoryPeriod) async {
        let unit = unitPreference.unit
        let temperatureUnit = temperaturePreference.unit
        let interval = period.interval(endingAt: clock.now, in: calendar)
        let newState: PressureState
        do {
            let entries = try await historyStore.entries(in: interval).execute()
            let charts = await PressureCharts.charting(entries, over: period, in: interval, unit: unit, temperatureUnit: temperatureUnit)
            newState = .loaded(charts, TimelineScrub())
        } catch is CancellationError {
            return
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries nothing the phone recorded.
            Self.logger.error("Reading the pressure history failed: \(String(describing: error), privacy: .public)")
            newState = .failed
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            Self.logger.error("Reading the pressure history failed: \(String(describing: error), privacy: .private)")
            newState = .failed
        }
        guard !Task.isCancelled else { return }
        pressure = newState
    }

    // The one place a selection changes after the charts load, which come with none.
    /// Moves the selection on the line charts by what the person did, over the moments they show.
    private func scrub(_ action: TimelineScrub.Action) {
        guard case .loaded(let charts, let selection) = pressure else { return }
        pressure = .loaded(charts, selection.applying(action, over: charts.moments(migraines: state.migraineStarts)))
    }

    /// The day and time a migraine added started at, in the screen's locale, calendar and time zone.
    private var dayAndTime: Date.FormatStyle {
        Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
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
            log: migraineLog, health: healthService, unkept: unkept, queue: healthQueue, undoClock: undoClock, dayAndTime: dayAndTime,
            reload: load, calendar: calendar
        )
    }

    // The list is read again before the deletion's state changes, which would cancel this task.
    /// Runs the deletion the person confirmed, then reads the list again.
    private func advance(from deletion: Deletion) async {
        guard case .deleting(let entry) = deletion else { return }
        // Awaiting a task's value doesn't cancel it: when the screen goes away meanwhile, this waits
        // for the removal to finish and then writes nothing.
        let result = await Deletion.removing(entry, from: migraineLog, health: healthService, unkept: unkept, queue: healthQueue).value
        await load()
        guard !Task.isCancelled else { return }
        self.deletion = result
    }
}
