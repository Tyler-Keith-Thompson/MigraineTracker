import Announcements
import Foundation
import MigraineLog
import MigraineLogging
import os
import SwiftUI
import TriggerFeature

// Its own type, so the screen's file stays short, as MigraineAddition is; it takes the screen's log
// rather than resolving its own, for MigraineAddition's reason. On the main actor, as the screen is:
// it reads and writes the screen's state.
/// What came before each entry on the history screen: the button in each row that opens the toggles
/// for it from the log's copy of the entry, the toggles in that row or under the migraine just added,
/// and the save each tap waits on.
@MainActor
struct TriggerEditor {
    nonisolated private static let logger = Logger(subsystem: "HistoryFeature", category: "TriggerEditor")

    /// Which entry's triggers are offered, and where.
    @Binding var editing: TriggerEditing
    /// The name being typed for Other, while its field shows.
    @Binding var naming: TriggerPicker.Naming?
    let log: MigraineLogStore
    /// Reads the list again, so each row says what came before its entry.
    let reload: () async -> Void
    /// The app's record of the entries whose save, removal or edit failed with no screen showing it.
    let lost: LostMigraines
    /// What the log says of the last action in it, which one here puts away.
    let notes: LogNotes
    /// Has VoiceOver say what each save ended in.
    let announcements: AnnouncementService

    /// Whether triggers are being saved, which the migraine added at a moment waits for.
    var isSaving: Bool {
        editing.isSaving
    }

    // The panel's Add is off while a save runs (MigraineAddition), but a toggle can be tapped while a
    // migraine added is being saved, and replacing that editing would cancel the task its save's end
    // shows in. Waiting for the save would need a second editing held aside, for a race a tap can
    // barely make, so the migraine added offers no toggles under its words then; its row still does.
    /// Offers the triggers of `entry`, just added, under the words about it, unless the triggers
    /// offered now are being saved.
    func offer(_ entry: MigraineEntry) {
        guard !isSaving else { return }
        editing = .added(.saved(entry))
        naming = nil
    }

    /// The copy of the entry with identifier `id` the toggles under the migraine added hold, with the
    /// triggers saved on it since, or nil when they hold no such entry.
    func offered(_ id: MigraineEntry.ID) -> MigraineEntry? {
        guard case .added(let selection) = editing, selection.entry.id == id else { return nil }
        return selection.entry
    }

    // A save of triggers looks for the entry in the hour of the start it holds, so the toggles take
    // the new start as the log does. No change of start runs while triggers are saved.
    /// Offers the toggles under the migraine added for `entry`, whose start moved, when they were
    /// offered for it.
    func moved(_ entry: MigraineEntry) {
        guard case .added(let selection) = editing, !selection.isSaving, selection.entry.id == entry.id else { return }
        editing = .added(.saved(entry))
    }

    /// Stops offering the triggers of `entry`, which is going from the log.
    func close(_ entry: MigraineEntry) {
        guard editing.selection?.entry.id == entry.id || editing.lists(entry.id) || editing.failed?.id == entry.id else { return }
        editing = .closed
        naming = nil
    }

    /// Stops offering any triggers, as the screen goes away.
    func closeAll() {
        editing = .closed
        naming = nil
    }

    /// Stops offering the triggers of an entry in the log, as the log goes away; those of the
    /// migraine just added, which History shows, stay.
    func closeListed() {
        switch editing {
        case .opening, .listed, .unread, .gone:
            closeAll()
        case .closed, .added:
            break
        }
    }

    /// The toggles for the migraine just added, while `addition` still names it.
    @ViewBuilder func added(_ addition: MigraineLogState) -> some View {
        if case .added(let selection) = editing, let entry = addition.taggable, selection.entry.id == entry.id {
            picker(selection)
        }
    }

    /// The toggles for `entry` in its row, while they are open there.
    @ViewBuilder func listed(_ entry: MigraineEntry) -> some View {
        if case .listed(let selection) = editing, selection.entry.id == entry.id {
            picker(selection)
        }
    }

    private func picker(_ selection: TriggerSelection) -> some View {
        let choosing = Binding {
            selection
        } set: { newSelection in
            // The toggles under the migraine just added aren't in the log.
            if case .listed = editing {
                notes.putAway()
            }
            editing = editing.replacing(with: newSelection)
        }
        return TriggerPicker(selection: choosing, naming: $naming, announcements: announcements)
    }

    /// The button in `entry`'s row that opens the toggles for it there, or, reading "Done" while
    /// they are open, closes them.
    ///
    /// - Parameters:
    ///   - dayAndTime: When the entry started, as VoiceOver says which one the button is for.
    ///   - isUnsaved: Whether the entry is still being saved, so the log can't yet change it.
    func button(for entry: MigraineEntry, dayAndTime: String, isUnsaved: Bool) -> EditTriggersButton {
        let isOpen = editing.lists(entry.id)
        let verb = entry.triggers.isEmpty ? "Add" : "Edit"
        return EditTriggersButton(
            title: isOpen ? "Done" : "\(verb) what came before it",
            label: isOpen
                ? "Done with what came before the \(entry.kind.name) of \(dayAndTime)"
                : "\(verb) what came before the \(entry.kind.name) of \(dayAndTime)",
            // Off while a save of triggers runs, so the toggles opened don't start from what the
            // list read before it, and while the entry itself is being saved.
            isBusy: isUnsaved || isSaving
        ) {
            if isOpen {
                closeAll()
            } else {
                notes.putAway()
                editing = .opening(entry)
                naming = nil
            }
        }
    }

    /// Does what `started` waits on: reads the log's copy of the entry whose row asked for its
    /// triggers, or saves the triggers a toggle asked for; then shows what that ended in, unless the
    /// screen went away or moved on meanwhile.
    func advance(from started: TriggerEditing) async {
        switch started {
        case .closed, .unread, .gone:
            return
        case .opening(let listed):
            await open(listed, from: started)
        case .added(let selection), .listed(let selection):
            await save(selection, from: started)
        }
    }

    // From the log's copy rather than the list's: a save whose end the list missed (one whose task a
    // migraine added cancelled, or Home's, still running when this screen read the list) leaves the
    // list's copy behind the log's, and a save replaces every trigger, so toggles started from it
    // would drop the ones saved meanwhile. Merging each save against the log's triggers was the other
    // way, but that read and the write would race a second save all the same, and it would change
    // what the log's API means for every caller; reading as the toggles open needs neither.
    /// Opens the toggles in the row of `listed` from the log's copy of it, reading the list again
    /// when that differs from the list's; or says that the log no longer holds it, or that it couldn't
    /// be read, when the list stays as it is.
    private func open(_ listed: MigraineEntry, from started: TriggerEditing) async {
        let stored: MigraineEntry?
        do {
            stored = try await log.entries(in: DateInterval(start: listed.start, duration: 0)).execute().first { $0.id == listed.id }
        } catch is CancellationError {
            return
        } catch let error as MigraineLogError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            Self.logger.error("Reading the entry before its triggers failed: \(String(describing: error), privacy: .public)")
            fail(.unread(listed), from: started)
            return
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            Self.logger.error("Reading the entry before its triggers failed: \(String(describing: error), privacy: .private)")
            fail(.unread(listed), from: started)
            return
        }
        if stored != listed {
            await reload()
        }
        guard let stored else {
            fail(.gone(listed), from: started)
            return
        }
        guard !Task.isCancelled, editing == started else { return }
        editing = .listed(.saved(stored))
    }

    /// Shows that the toggles `started` asked for couldn't be opened, as `failure` says, and has
    /// VoiceOver say it, unless the screen went away or moved on meanwhile.
    private func fail(_ failure: TriggerEditing, from started: TriggerEditing) {
        guard !Task.isCancelled, editing == started else { return }
        editing = failure
        if let words = failure.failureWords { announcements.announce(words) }
    }

    /// That an entry's toggles couldn't be opened, in its row or over the log while no row shows it.
    @ViewBuilder var failure: some View {
        if let words = editing.failureWords {
            FailureWords(words)
                .accessibilityIdentifier("entryTriggersFailure")
        }
    }

    // The list is read again before the editing changes, which would cancel this task, so each row
    // says what its entry now holds. When the task was cancelled first (a migraine added, or the
    // screen leaving), that read is skipped or its end dropped, so `lost` counts the save, for which
    // whichever history screen shows then reads the list. An earlier failure on the app's card is put
    // away as this starts, as the toggles say what becomes of it now.
    /// Saves the triggers `selection` waits on, then shows what the save ended in, or hands it to `lost`
    /// when the screen went away or moved on meanwhile.
    private func save(_ selection: TriggerSelection, from started: TriggerEditing) async {
        guard selection.isSaving else { return }
        let edit = EntryEdit.triggers(selection.shown)
        lost.dismiss(LostMigraine.Identifier(of: .edit(edit), to: selection.entry))
        guard let result = await selection.outcome(log: log) else { return }
        if !result.failed {
            lost.made(edit, to: selection.entry.id)
            await reload()
        }
        guard !Task.isCancelled, editing == started else {
            lost.abandon(edit, to: selection.entry, isMade: !result.failed)
            return
        }
        if case .listed = started, !result.failed {
            notes.putAwayConfirmations()
        }
        editing = started.replacing(with: result)
    }
}
