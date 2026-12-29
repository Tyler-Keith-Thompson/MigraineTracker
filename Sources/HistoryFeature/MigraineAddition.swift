import Afluent
import Announcements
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
/// Adding a migraine on the History screen, at a moment on its charts with one tap or at a date and
/// time given in a sheet: the save, Undo's time, the removal and the copy to Health that `addition`
/// waits on, the same as Home's button; the callout that says it was added, over the chart where the
/// moment's callout was or under "Add a past migraine"; the sheet that gives or moves its start, and
/// the change `startChange` waits on; and the toggles for what came before it, under its callout.
@MainActor
struct MigraineAddition {
    /// Where adding the migraine stands, which the callout shows.
    @Binding var addition: MigraineLogState
    /// The start of the migraine added, the range it can move in and where it was added from, or nil
    /// before one is added.
    @Binding var added: AddedMigraine?
    /// Whether the callout of the moment selected shows over the chart: false once a migraine is
    /// added, so the callout about it shows instead, until the person scrubs or closes it.
    @Binding var showsCallout: Bool
    // A binding, so the end of a save reads whether the log shows then, not as the save started.
    /// Whether "Your log" shows over the screen, and so over the callout.
    @Binding var showsLog: Bool
    /// Where a change to the start of the migraine added stands.
    @Binding var startChange: StartChange
    /// Every entry the list holds, or nil while the log isn't read.
    let entries: [MigraineEntry]?
    /// The kind of pain a tap adds: the person's main kind.
    let kind: PainKind
    /// The time now, by the log's clock, which says whether the start is today's.
    let now: Date
    let log: MigraineLogStore
    let health: HealthService
    /// The app's records of the migraines not kept yet, and of those whose copy in Health still has to go.
    let records: HealthSyncRecords
    /// The app's record of the entries whose save, removal or edit failed with no screen showing it.
    let lost: LostMigraines
    let queue: SerialTaskQueue
    /// The clock Undo's ten seconds run on.
    let undoClock: AnyClock<Duration>
    /// Reads the list again, and with it the lines' marks.
    let reload: () async -> Void
    /// What came before each entry, which the migraine added is offered once saved.
    let triggers: TriggerEditor
    /// How the screen writes a start, in its locale, calendar and time zone.
    let dates: EntryDateStyles
    /// What has VoiceOver say what became of a tap.
    let announcements: AnnouncementService

    /// What the callout and VoiceOver say when a change of start wasn't saved.
    private static let startNotSaved = "That time wasn't saved. Try again."

    /// Whether a migraine can be added now: none is being saved or removed, no triggers are being
    /// saved, and no change of start is.
    var canAdd: Bool {
        !addition.isBusy && !triggers.isSaving && !startChange.isSaving
    }

    // The moment's start up to an hour long, its middle past that (BackdatedStart), so a tap adds
    // what the person most likely meant, which the button says before the tap, and Change time moves
    // it when it isn't.
    /// Adds a migraine of the main kind at `moment`, starting no earlier than `earliest` and no later
    /// than `now`, unless one can't be added now.
    func add(at moment: PressureMoment, notBefore earliest: Date) {
        guard canAdd else { return }
        add(AddedMigraine(start: backdate(at: moment, notBefore: earliest), origin: .chartMoment))
    }

    // By the same `now` as the add, so the start the button says is the start a tap logs.
    /// The start a migraine added at `moment` takes, no earlier than `earliest` and no later than now.
    func backdate(at moment: PressureMoment, notBefore earliest: Date) -> BackdatedStart {
        BackdatedStart(in: moment.interval, notBefore: earliest, now: now)
    }

    /// Adds a migraine of the main kind at the start `added` holds.
    func add(_ added: AddedMigraine) {
        // The migraine Undo was offered for is kept once another takes its place, as on Home.
        if case .logged(let previous) = addition {
            HealthSync.save(previous, to: health, records: records, on: queue)
        }
        self.added = added
        showsCallout = false
        startChange = .closed
        addition = .saving(MigraineEntry(start: added.start.start, kind: kind))
    }

    /// The callout that says what became of the migraine added from `origin`, closed by `close`, or
    /// nil while it says nothing or the migraine added came from elsewhere.
    func callout(from origin: AddedMigraine.Origin, close: @escaping () -> Void) -> AddedMigraineCallout? {
        guard added?.origin == origin, let words = addition.additionWords(dates, now: now) else { return nil }
        let entry: MigraineEntry? = addition.taggable ?? addition.undoable
        let nearbyStart: Date? = entry.flatMap(nearby(to:))
        let nearbyWords: String? = nearbyStart.map { start in "You logged one at \(start.formatted(dates.timeOfDay))." }
        var changeTime: (() -> Void)?
        if let taggable = addition.taggable, let backdate = added?.start {
            changeTime = { openSheet(taggable, backdate) }
        }
        var undoAction: (() -> Void)?
        if addition.undoable != nil {
            undoAction = { undo() }
        }
        var changeFailure: String?
        if let entry, startChange.failed?.id == entry.id {
            changeFailure = Self.startNotSaved
        }
        return AddedMigraineCallout(
            words: words,
            nearby: nearbyWords,
            undo: undoAction,
            changeTime: changeTime,
            isBusy: addition.isBusy || startChange.isSaving,
            changeFailure: changeFailure,
            close: close
        )
    }

    /// The toggles for what came before the migraine added from `origin`, under its callout, or
    /// nothing when it came from elsewhere.
    @ViewBuilder func panel(for origin: AddedMigraine.Origin) -> some View {
        if added?.origin == origin {
            triggers.added(addition)
        }
    }

    /// The sheet that gives or moves the start, while it shows.
    @ViewBuilder var sheet: some View {
        switch startChange {
        case .adding(let backdate):
            pastMigraineSheet(backdate)
        case .choosing(let entry, let backdate), .saving(let entry, let backdate):
            MigraineStartSheet(
                kind: entry.kind,
                purpose: .change,
                range: backdate.range,
                start: Binding {
                    backdate.start
                } set: { date in
                    if case .choosing = startChange {
                        startChange = .choosing(entry, backdate.moved(to: date))
                    }
                },
                isSaving: startChange.isSaving,
                dates: dates,
                save: saveStart,
                cancel: { startChange = .closed }
            )
        case .closed, .failed:
            EmptyView()
        }
    }

    /// Whether the sheet that moves the start shows; swiping it away cancels.
    var sheetIsPresented: Binding<Bool> {
        let startChange = $startChange
        return Binding {
            startChange.wrappedValue.showsSheet
        } set: { shows in
            guard !shows else { return }
            switch startChange.wrappedValue {
            case .adding, .choosing: startChange.wrappedValue = .closed
            case .closed, .saving, .failed: break
            }
        }
    }

    /// Whether going from `old` to `new` is a migraine a tap added being saved, the moment its mark
    /// lands on the chart, which a success haptic marks.
    nonisolated static func saved(from old: MigraineLogState, to new: MigraineLogState) -> Bool {
        switch (old, new) {
        case (.saving, .logged): true
        default: false
        }
    }

    // Its toggles go with it, so a save of them still running that fails is told on the app's card if the
    // migraine stays.
    /// Takes back the migraine just added.
    func undo() {
        guard let entry = addition.undoable, !addition.isBusy, !startChange.isSaving else { return }
        triggers.close(entry)
        addition = .removing(entry)
    }

    /// Opens the sheet over `entry`, its wheel at the entry's start.
    private func openSheet(_ entry: MigraineEntry, _ backdate: BackdatedStart) {
        guard !addition.isBusy, !startChange.isSaving else { return }
        startChange = .choosing(entry, backdate.moved(to: entry.start))
    }

    /// Saves the start the sheet shows.
    private func saveStart() {
        guard case .choosing(let entry, let backdate) = startChange else { return }
        startChange = backdate.start == entry.start ? .closed : .saving(entry, backdate)
    }

    // Of the same kind and not the one added, which the list holds too once it is read again.
    /// When the entry of `entry`'s kind logged nearest its start started, when one is within an hour.
    private func nearby(to entry: MigraineEntry) -> Date? {
        let others = (entries ?? []).filter { $0.id != entry.id && $0.kind.category == entry.kind.category }
        guard let added else { return nil }
        return added.start.moved(to: entry.start).nearestMigraine(among: others.map(\.start))
    }

    // The work each state waits on is Home's too (MigraineLogState.outcome). The list, and with it
    // the lines' marks, is read again before the state changes, which would cancel this task.
    /// Does what `addition` waits on: the save or the removal a tap started, Undo's time, or the copy
    /// to Health once the migraine is kept; then shows what it ended in. A save or a removal that failed
    /// while the log covers the callout is told over the log instead, as one is once the screen is gone.
    func advance(from addition: MigraineLogState) async {
        let outcome = await addition.outcome(
            log: log, health: health, records: records, queue: queue, undoClock: undoClock
        )
        guard let result = outcome else { return }
        if case .removed(let entry) = result { lost.removed(entry) }
        if result.changesTheLog {
            await reload()
        }
        // A tap can change the state after the work ends and before SwiftUI cancels this task, so
        // the work ends only the state it was started for, never a newer one. An end the screen
        // doesn't show offers no Undo, so it is kept, and a save or a removal that failed is told over
        // the next screen.
        guard !Task.isCancelled, self.addition.compareExchange(expected: addition, desired: result) else {
            result.abandon(health: health, records: records, lost: lost, queue: queue)
            return
        }
        // Under the log the callout can't be seen, so the app's card says it, and VoiceOver with it. The
        // moment's callout comes back, as × on this one would bring it.
        if showsLog, result.isFailure {
            self.addition = .ready
            showsCallout = true
            result.abandon(health: health, records: records, lost: lost, queue: queue)
            return
        }
        if case .logged(let entry) = result {
            triggers.offer(entry)
        }
        // VoiceOver says the words that appear after a tap, which a person who can't see them would
        // otherwise have to go looking for.
        if result.answersATap, let words = result.additionWords(dates, now: now) {
            announcements.announce(words)
        }
    }

    // The save runs in a task of its own, as the migraine's own save does, so going away mid-save
    // doesn't leave the log half asked; only what the screen shows after belongs to this task.
    /// Saves the start `startChange` waits on, then reads the list again and moves the migraine the
    /// callout, Undo and the toggles hold to it; or says it wasn't saved. A change whose end the screen
    /// doesn't show is handed to `lost`, and Health's copy, made as the screen went, moved to it.
    func advance(from startChange: StartChange) async {
        guard case .saving(let entry, let backdate) = startChange else { return }
        let log = log
        let start = backdate.start
        let edit = EntryEdit.start(start)
        lost.dismiss(LostMigraine.Identifier(of: .edit(edit), to: entry))
        let result = await Task { try await edit.saving(on: entry, in: log).execute() }.result
        let isMade = if case .success = result { true } else { false }
        if isMade { lost.made(edit, to: entry.id) }
        await reload()
        guard !Task.isCancelled, self.startChange == startChange else {
            if isMade {
                HealthSync.replace(entry, with: edit.applied(to: entry), health: health, records: records, on: queue)
            }
            lost.abandon(edit, to: entry, isMade: isMade)
            return
        }
        guard isMade else {
            self.startChange = .failed(entry)
            announcements.announce(Self.startNotSaved)
            return
        }
        // From the toggles' copy when they hold this entry, which carries the triggers saved since.
        let current = triggers.offered(entry.id) ?? entry
        let moved = current.replacingStart(with: start)
        added?.start = backdate
        self.startChange = .closed
        move(entry, to: moved)
        if let words = self.addition.additionWords(dates, now: now) {
            announcements.announce(words)
        }
    }

    // Coming back to a change still being saved would make it, and tell of it, a second time.
    /// Forgets the change of start being saved, for a screen going away, whose task hands over what it ends in.
    func leave() {
        if startChange.isSaving { startChange = .closed }
    }

    // While Undo shows, the migraine isn't in Health yet: its Undo starts its ten seconds again at
    // the new start. Once kept, Health holds it at the old start: that sample is deleted and the
    // kept state's own copy writes the new one. A copy of the old start still waiting on the Health
    // queue when the change lands is written and then deleted, and the next catch-up writes the new.
    /// Moves the migraine `addition` holds as `entry` to `moved`, and the toggles with it.
    private func move(_ entry: MigraineEntry, to moved: MigraineEntry) {
        switch addition {
        case .logged(let held) where held.id == entry.id:
            addition = .logged(moved)
        case .kept(let held) where held.id == entry.id:
            HealthSync.delete(held, from: health, removals: records.removals, on: queue)
            records.unkept.insert(moved)
            addition = .kept(moved)
        default:
            break
        }
        triggers.moved(moved)
    }
}

extension MigraineLogState {
    /// Whether this is a save or a removal that failed.
    fileprivate var isFailure: Bool {
        switch self {
        case .failed, .notRemoved: true
        case .ready, .saving, .logged, .kept, .removing, .removed: false
        }
    }
}

extension StartChange {
    /// The entry whose change of start wasn't saved, or nil.
    fileprivate var failed: MigraineEntry? {
        if case .failed(let entry) = self { entry } else { nil }
    }
}
