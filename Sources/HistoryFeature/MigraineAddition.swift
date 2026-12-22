import Afluent
import Clocks
import HealthService
import MigraineLog
import MigraineLogging
import PressureTimelineModule
import SwiftUI

// Its own type, so the screen's file stays short. It takes the screen's services rather than
// resolving its own: the screen resolves them once, from the container it was made in, where a
// value made again with each body would resolve from whichever container is current then. On the
// main actor, as the screen is: it reads and writes the screen's state.
/// Adding a migraine at a moment on the History charts: the panel under the readout that asks when
/// it started while `backdate` holds a start, what the screen says about the migraine added, with
/// Undo and the toggles for what came before it, and the work `addition` waits on (the save, Undo's
/// time, the removal, the copy to Health), the same as Home's button.
@MainActor
struct MigraineAddition {
    /// Where adding the migraine stands, which the words under the readout show.
    @Binding var addition: MigraineLogState
    /// The start the panel asks about, or nil while the panel is closed.
    @Binding var backdate: BackdatedStart?
    /// When each migraine the list holds started, or nil while the log isn't read.
    let migraineStarts: [Date]?
    let log: MigraineLogStore
    let health: HealthService
    /// The app's record of the migraines not kept yet.
    let unkept: UnkeptMigraines
    let queue: SerialTaskQueue
    /// The clock Undo's ten seconds run on.
    let undoClock: AnyClock<Duration>
    /// Reads the list again, and with it the lines' marks.
    let reload: () async -> Void
    /// What came before each entry, which the migraine added is offered once saved.
    let triggers: TriggerEditor
    /// How the screen writes a start, in its locale, calendar and time zone: the panel's day and
    /// time, the words about the migraine added, and the calendar the panel's steps move the start
    /// by.
    let dates: EntryDateStyles

    // The panel above the words, so a migraine added while Undo shows for the one before reads in
    // the order it happened.
    /// The panel that asks when the migraine started, while `backdate` holds a start, then what the
    /// screen says about the migraine added, with Undo, and the toggles for what came before it.
    @ViewBuilder var panel: some View {
        if let backdate {
            MigraineStartConfirmation(
                backdate: backdate,
                nearby: backdate.nearestMigraine(among: migraineStarts ?? []),
                dates: dates,
                // Off while triggers are being saved too, as the migraine added would take the toggles
                // from the entry they are saved on (TriggerEditor.offer).
                isBusy: addition.isBusy || triggers.isSaving,
                step: stepStart,
                add: addMigraine,
                cancel: { self.backdate = nil }
            )
        }
        AddedMigraineAnswer(state: addition, words: addition.additionWords(dates.dayAndTime), undo: undo)
        triggers.added(addition)
    }

    // By the screen's calendar, so a day across a change to or from daylight saving time keeps the
    // time of day.
    /// Moves the panel's start by `value` of `component`, held between the period's start and now.
    private func stepStart(by component: Calendar.Component, _ value: Int) {
        guard let backdate else { return }
        self.backdate = backdate.moved(to: dates.calendar.date(byAdding: component, value: value, to: backdate.start) ?? backdate.start)
    }

    /// Adds the migraine the panel asked about, at the start it shows, and closes the panel.
    private func addMigraine() {
        guard let backdate, !addition.isBusy, !triggers.isSaving else { return }
        // The migraine Undo was offered for is kept once another takes its place, as on Home.
        if case .logged(let previous) = addition {
            HealthSync.save(previous, to: health, unkept: unkept, on: queue)
        }
        self.backdate = nil
        addition = .saving(MigraineEntry(start: backdate.start))
    }

    /// Takes back the migraine just added.
    func undo() {
        guard let entry = addition.undoable, !addition.isBusy else { return }
        addition = .removing(entry)
    }

    // The work each state waits on is Home's too (MigraineLogState.outcome). The list, and with it
    // the lines' marks, is read again before the state changes, which would cancel this task.
    /// Does what `addition` waits on: the save or the removal a tap started, Undo's time, or the copy
    /// to Health once the migraine is kept; then shows what it ended in.
    func advance(from addition: MigraineLogState) async {
        guard let result = await addition.outcome(log: log, health: health, unkept: unkept, queue: queue, undoClock: undoClock) else {
            return
        }
        if result.changesTheLog {
            await reload()
        }
        // A tap can change the state after the work ends and before SwiftUI cancels this task, so
        // the work ends only the state it was started for, never a newer one. An end the screen
        // doesn't show offers no Undo, so it is kept.
        guard !Task.isCancelled, self.addition.compareExchange(expected: addition, desired: result) else {
            result.abandon(health: health, unkept: unkept, queue: queue)
            return
        }
        if case .logged(let entry) = result {
            triggers.offer(entry)
        }
        // VoiceOver says the words that appear after a tap, which a person who can't see them would
        // otherwise have to go looking for.
        if result.answersATap, let words = result.additionWords(dates.dayAndTime) {
            AccessibilityNotification.Announcement(words).post()
        }
    }
}
