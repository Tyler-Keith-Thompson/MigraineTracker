import DesignSystem
import MigraineLog
import MigraineLogging
import SwiftUI

// A screen of its own, pushed from the row at the foot of History, so History holds the charts
// alone and a long log doesn't make it scroll. It holds no state of its own but VoiceOver's focus:
// the list, the question, the deletion, the migraine added and the toggles are History's, whose
// tasks run them and outlive this screen going back, so a deletion confirmed here runs to its end.
// Bindings rather than values, so this screen, once pushed, follows each change of them.
/// Every entry the person logged that the filter shows, newest first: "Your log".
///
/// Each entry is a row parted from the next by a hairline (a card while its toggles are open) that
/// shows its kind ("Migraine", "Joint pain in the knees"), beside its symbol once the log holds
/// another kind than migraine, the day and the time it started, and what came before it once the
/// person says ("Before it: poor sleep, stress"); then "Change time", which opens a wheel of the day,
/// hour and minute it started, any time up to now, and "Change kind", which opens the kinds of pain
/// Home logs, its own shown chosen, each saved once picked, Apple Health's copy following; then an
/// "Add what came before it" button ("Edit what came before it" once it has some), which opens the
/// same toggles as Home's in the row and reads "Done" while they show, and a "Delete" button. One set
/// of toggles shows at a time, and those open in a row close as the screen goes back.
///
/// Delete asks "Delete this migraine?", naming the entry's kind, before it deletes anything; once
/// the person confirms, the entry is removed from the log and the list is read again. A migraine
/// just added can't be deleted while it is still being saved; its button comes on once the save
/// ends. With nothing logged yet, the screen says how to log a migraine; when the log can't be read,
/// or an entry couldn't be deleted or changed, it says so in plain words.
struct HistoryLog: View {
    /// The log as History last read it.
    @Binding var state: HistoryView.ViewState
    /// The person's pick of kinds, which the list shows by while the log holds its kind and another.
    @Binding var filter: PainKindFilter
    // Apart from the deletion (MT-138): SwiftUI closes the dialog after Delete's action through the
    // binding it was presented with, made while it was still asking, and on a device what that
    // binding's setter reads is the state as it stood then. A dismissal that wrote the deletion from
    // what it read put it back to idle over the removal Delete had just started, which cancelled the
    // task that shows the removal's end, so the entry stayed listed until History was read again.
    // The dismissal writes only this, and reads nothing.
    /// The entry the person tapped Delete on and is being asked about, or nil while nothing is asked.
    @Binding var asking: MigraineEntry?
    /// Where deleting an entry stands.
    @Binding var deletion: HistoryView.Deletion
    /// Where adding a migraine at a moment on History's chart stands, whose entry can't be deleted
    /// while it is saved.
    @Binding var addition: MigraineLogState
    /// What came before each entry, with History's log.
    let triggers: TriggerEditor
    /// When each entry started and its kind, with History's log.
    let changes: EntryEditor
    /// How the list writes when an entry started.
    let dates: EntryDateStyles
    // Where VoiceOver goes when the dialog closes: back to the Delete button it came from after
    // Cancel, and to the title after Delete, since that button goes with its row.
    @AccessibilityFocusState private var focus: Focus?
    @ScaledSpacing(.betweenGroups) private var groupSpacing
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: groupSpacing) {
                Text("Your log")
                    .font(.screenTitle)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focus, equals: .header)
                if let entry = deletion.failed {
                    ScreenSentence("That \(entry.kind.name) wasn't deleted. Try again.")
                }
                content
            }
            // The rows span the width between the margins, so each Delete ends at the trailing one;
            // the sentences keep to the readable width (ScreenSentence).
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.margin)
        }
        .background(Color.surface)
        .toolbar(.visible, for: .navigationBar)
        .sheet(isPresented: changes.sheetIsPresented) {
            changes.sheet
        }
        .onDisappear {
            triggers.closeListed()
        }
    }

    /// The filter the list shows by: the person's pick while the log as last read holds its kind and
    /// another, else all.
    private var shownFilter: PainKindFilter {
        filter.resolved(among: state.lastReadCategories)
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .loading:
            // The log is read in a moment; nothing to show meanwhile.
            EmptyView()
        case .empty:
            ScreenSentence("No migraines logged yet. Tap \"I have a migraine\" on Home when one starts.")
        case .entries(let entries):
            let shown = entries.filter(shownFilter.includes)
            VStack(alignment: .leading, spacing: rowSpacing) {
                ForEach(shown) { entry in
                    row(entry)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            // While this screen shows, the entries listed change when one is deleted (or arrives
            // from another device), so a deleted row slides away and the rows under it close up
            // (MT-140), rather than vanishing; at once under Reduce Motion.
            .animation(reduceMotion ? nil : .default, value: shown.map(\.id))
        case .failed:
            ScreenSentence(shownFilter.listUnknown(logHoldsOtherKinds: state.holdsOtherKinds))
        }
    }

    private func row(_ entry: MigraineEntry) -> some View {
        let dayAndTime = "\(entry.start.formatted(dates.day)) at \(entry.start.formatted(dates.timeOfDay))"
        return LoggedEntryRow(isOpen: triggers.editing.lists(entry.id)) {
            LoggedEntrySummary(
                entry: entry,
                day: dynamicTypeSize.isAccessibilitySize ? dates.shortDay : dates.day,
                timeOfDay: dates.timeOfDay,
                showsSymbol: state.holdsOtherKinds
            )
            changes.failure(for: entry)
            changes.buttons(for: entry, dayAndTime: dayAndTime, isOff: deletion.isDeleting || addition.isBusy)
            LoggedEntryActions {
                triggers.button(for: entry, dayAndTime: dayAndTime, isUnsaved: addition.isSaving(entry))
                // Off while the migraine just added is still being saved (the list is read again
                // before the save ends, so it can show): the save's end is kept whether or not the
                // screen shows it, and its copy to Health could land after this deletion removed it
                // there. VoiceOver reads the buttons apart from their rows, so each says which entry
                // it deletes, and, while it's off for the save, why ("dimmed" alone wouldn't say).
                DeleteEntryButton(
                    label: "Delete the \(entry.kind.name) of \(dayAndTime)",
                    hint: addition.isSaving(entry) ? "It can be deleted once it's saved." : "",
                    isOff: deletion.isDeleting || addition.isSaving(entry) || changes.isSaving
                ) {
                    // Asking again puts the last failure's words away, as the person is trying again.
                    if deletion.failed != nil {
                        deletion = .idle
                    }
                    asking = entry
                }
                .accessibilityFocused($focus, equals: .deleteButton(entry.id))
                // On the button rather than the list (MT-140), so in a regular width, where the
                // dialog is a popover, it points at the entry it asks about; in a compact one it is
                // the same action sheet. Only the row asked about presents it, so one shows at a time.
                .confirmationDialog(
                    "Delete this \(entry.kind.name)?",
                    isPresented: isAsking(about: entry),
                    titleVisibility: .visible
                ) {
                    Button("Delete", role: .destructive) {
                        // Undo's time running out, or the end of a removal Undo started, would keep
                        // the migraine after this removes it, so let go of it. A save still running
                        // can't be let go of this way, as its end is kept even when the screen doesn't
                        // show it, so the row's Delete is off until the save ends.
                        if addition.unkept?.id == entry.id {
                            addition = .ready
                        }
                        triggers.close(entry)
                        asking = nil
                        deletion = .deleting(entry)
                        focus = .header
                    }
                    Button("Cancel", role: .cancel) {
                        asking = nil
                        focus = .deleteButton(entry.id)
                    }
                }
            }
            triggers.listed(entry)
        }
    }

    /// `entry`'s dialog shows while it is the entry asked about; dismissing it, after Delete, Cancel
    /// or a tap outside, asks no more and leaves the deletion as the button left it.
    private func isAsking(about entry: MigraineEntry) -> Binding<Bool> {
        Binding {
            asking?.id == entry.id
        } set: { isPresented in
            if !isPresented {
                asking = nil
            }
        }
    }
}

extension HistoryLog {
    /// What VoiceOver's focus returns to when the dialog closes.
    enum Focus: Hashable {
        /// The log's title.
        case header
        /// The Delete button of the entry with this identifier.
        case deleteButton(MigraineEntry.ID)
    }
}
