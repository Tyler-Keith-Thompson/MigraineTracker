import Afluent
import Announcements
import DesignSystem
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import PainKindFeature
import SwiftUI

// Its own type, so the screen's file stays short, as TriggerEditor is; it takes the screen's log
// and services rather than resolving its own, for MigraineAddition's reason. On the main actor, as
// the screen is: it reads and writes the screen's state. Two buttons and two sheets, a wheel for the
// start and the kinds for the kind, rather than one sheet of both: each is one question with one
// answer, the start's wheel is the sheet a migraine added at a moment already moves its start with,
// and the kinds are the buttons Home logs another kind with. Rejected: a single "Edit" sheet holding
// the wheel and the kinds, a second form of the kinds' steps inside a scrolling wheel; and a menu
// behind one "Change" button, which hides what it offers until tapped.
/// Changing when an entry in "Your log" started and what kind of pain it was: the buttons in its
/// row, the sheets they open, and the save each waits on, with Health's copy following.
@MainActor
struct EntryEditor {
    /// Where a change stands.
    @Binding var change: EntryChange
    /// Where adding a migraine at a moment stands, whose entry the change is handed to when it holds it.
    @Binding var addition: MigraineLogState
    let log: MigraineLogStore
    let health: HealthService
    /// The app's records of the migraines not kept yet, and of those whose copy in Health still has to go.
    let records: HealthSyncRecords
    /// The app's record of the changes that failed with no screen showing it, which follows a change of
    /// an entry it holds.
    let lost: LostMigraines
    let queue: SerialTaskQueue
    /// The time now, by the log's clock: the latest start the wheel allows.
    let now: Date
    /// Reads the list again, and with it the lines' marks.
    let reload: () async -> Void
    /// What came before each entry, whose toggles follow the entry changed.
    let triggers: TriggerEditor
    /// How the screen writes a start, in its locale, calendar and time zone.
    let dates: EntryDateStyles
    /// What has VoiceOver say what became of a change.
    let announcements: AnnouncementService

    /// Whether a change is being saved, which turns off the row's other buttons.
    var isSaving: Bool {
        change.isSaving
    }

    /// The buttons in `entry`'s row that change when it started and its kind.
    ///
    /// - Parameters:
    ///   - dayAndTime: When the entry started, as VoiceOver says which one the buttons are for.
    ///   - isOff: Whether the entry is being saved or removed, so the log can't change it now.
    func buttons(for entry: MigraineEntry, dayAndTime: String, isOff: Bool) -> some View {
        let isOff = isOff || change.isSaving || triggers.isSaving
        return LoggedEntryActions(areAsWideAsTheirWords: true) {
            ChangeEntryButton(
                title: "Change time",
                label: "Change when the \(entry.kind.name) of \(dayAndTime) started",
                hint: "Asks for the day and time it started",
                identifier: "changeEntryStart",
                isOff: isOff
            ) {
                open(.start(entry, entry.start))
            }
            ChangeEntryButton(
                title: "Change kind",
                label: "Change what kind of pain the \(entry.kind.name) of \(dayAndTime) was",
                hint: "Asks what kind of pain it was",
                identifier: "changeEntryKind",
                isOff: isOff
            ) {
                open(.kind(entry, PainKindPicker.Choice(name: entry.kind.otherName?.description ?? "")))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What the last change ended in, that it was saved or that it wasn't, or nothing while the log
    /// says nothing of one: in the row of the entry it was of, or over the log while no row shows it.
    @ViewBuilder var outcome: some View {
        switch change {
        case .saved(let sheet, let changed):
            SavedNote(words(for: changed, from: sheet))
                .accessibilityIdentifier("entryChangeSaved")
        case .failed(let entry):
            FailureWords(failureWords(for: entry))
                .accessibilityIdentifier("entryChangeFailure")
        case .closed, .choosing, .saving:
            EmptyView()
        }
    }

    /// What the row of `entry` and VoiceOver say when its change wasn't saved.
    private func failureWords(for entry: MigraineEntry) -> String {
        "That change to the \(entry.kind.name) wasn't saved. Try again."
    }

    /// The sheet that shows, while it does.
    @ViewBuilder var sheet: some View {
        switch change.sheet {
        case .start(let entry, let start):
            MigraineStartSheet(
                kind: entry.kind,
                purpose: .change,
                // Any time up to now: the entry may have been logged from Home or the watch, long
                // after it started, and a start still to come isn't one.
                range: Date.distantPast ... max(now, entry.start),
                start: Binding {
                    start
                } set: { date in
                    if case .choosing = change {
                        change = .choosing(.start(entry, date))
                    }
                },
                isSaving: change.isSaving,
                dates: dates,
                save: { save(entry.replacingStart(with: start)) },
                cancel: { change = .closed }
            )
        case .kind(let entry, let choice):
            EntryKindSheet(
                entry: entry,
                choice: Binding {
                    choice
                } set: { newChoice in
                    if case .choosing = change {
                        change = .choosing(.kind(entry, newChoice))
                    }
                },
                isSaving: change.isSaving,
                pick: { kind in save(entry.replacingKind(with: kind)) },
                cancel: { change = .closed }
            )
        case nil:
            EmptyView()
        }
    }

    /// Whether a sheet shows; swiping it away cancels, but not while saving.
    var sheetIsPresented: Binding<Bool> {
        let change = $change
        return Binding {
            change.wrappedValue.sheet != nil
        } set: { shows in
            if !shows, case .choosing = change.wrappedValue {
                change.wrappedValue = .closed
            }
        }
    }

    // The toggles open in the row hold the list's copy, whose start a save of triggers finds the
    // entry by, so they close; the person opens them again on the changed entry.
    /// Opens `sheet`, unless a change is being saved.
    private func open(_ sheet: EntryChange.Sheet) {
        guard !change.isSaving else { return }
        triggers.notes.putAway()
        triggers.close(sheet.entry)
        change = .choosing(sheet)
    }

    /// Saves `changed` in place of the entry the sheet shows, or closes the sheet when it changes nothing.
    private func save(_ changed: MigraineEntry) {
        guard case .choosing(let sheet) = change else { return }
        change = changed == sheet.entry ? .closed : .saving(sheet, changed: changed)
    }

    // The save runs in a task of its own, and Health's copy is replaced there once it lands, so going
    // away mid-save leaves neither half done; only what the screen shows after belongs to this task.
    // The list is read again before the change's state does, which would cancel this task. An earlier
    // failure of the same change on the app's card is put away as this starts, as the row says what
    // becomes of it now.
    /// Saves the change `started` waits on, then reads the list again and hands the changed entry
    /// to the migraine added and the toggles when they hold it; then says it was saved, or that it
    /// wasn't. A change whose end the screen doesn't show is handed to `lost`.
    func advance(from started: EntryChange) async {
        guard case .saving(let sheet, let changed) = started else { return }
        let edit = sheet.edit(to: changed)
        lost.dismiss(LostMigraine.Identifier(of: .edit(edit), to: sheet.entry))
        let isMade = await edit.make(to: sheet.entry, in: log, health: health, records: records, queue: queue).value
        if isMade { lost.made(edit, to: changed.id) }
        await reload()
        guard !Task.isCancelled, change == started else {
            lost.abandon(edit, to: sheet.entry, isMade: isMade)
            return
        }
        guard isMade else {
            change = .failed(sheet.entry)
            announcements.announce(failureWords(for: sheet.entry))
            return
        }
        triggers.notes.putAwayConfirmations()
        change = .saved(sheet, changed: changed)
        handOver(changed)
        announcements.announce(words(for: changed, from: sheet))
    }

    // Coming back to a change still being saved would make it, and tell of it, a second time.
    /// Forgets the change being saved, for a screen going away, whose task hands over what it ends in.
    func leave() {
        if change.isSaving { change = .closed }
    }

    // While Undo shows, Health doesn't hold the migraine yet: Undo's time starts again over the
    // changed copy, which is what its end keeps. Once kept, the replacement above wrote it; the kept
    // state holds the changed copy so the screen's words say what the log does.
    /// Hands `changed` to the migraine added and the toggles under it, when they hold it.
    private func handOver(_ changed: MigraineEntry) {
        switch addition {
        case .logged(let held) where held.id == changed.id:
            addition = .logged(changed)
        case .kept(let held) where held.id == changed.id:
            addition = .kept(changed)
        default:
            break
        }
        triggers.moved(changed)
    }

    /// What the entry's row and VoiceOver say once a change is saved: "Migraine moved to Tuesday, December 15, 2026 at
    /// 3:00 PM", or "Changed to joint pain in the knees".
    private func words(for changed: MigraineEntry, from sheet: EntryChange.Sheet) -> String {
        switch sheet {
        case .start:
            "\(changed.kind.title) moved to \(dates.dayAndTime(changed.start))"
        case .kind:
            "Changed to \(changed.kind.name)"
        }
    }
}

extension PainKind {
    /// The name of another kind, or nil for a kind the app lists.
    fileprivate var otherName: PainName? {
        if case .other(let name) = self { name } else { nil }
    }
}
