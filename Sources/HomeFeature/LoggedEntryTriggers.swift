import Announcements
import MigraineLog
import MigraineLogging
import SwiftUI
import TriggerFeature

// Its own view, so the screen's file stays short; the selection and the name typed stay the
// screen's, which its tests read and which it clears for each entry logged. The save runs in a task
// here, keyed by the selection, as the screen's log button starts its save through its state.
/// What came before the entry Home just logged: "Anything that came before it?" and its toggles
/// (`TriggerPicker`), while the screen offers the entry, and the save each tap waits on.
struct LoggedEntryTriggers: View {
    /// The entry the screen offers the triggers of, or nil while it offers none.
    let offered: MigraineEntry?
    /// Where the triggers stand: for the entry last logged, or nil before any.
    @Binding var selection: TriggerSelection?
    /// The name being typed for Other, while its field shows.
    @Binding var naming: TriggerPicker.Naming?
    let log: MigraineLogStore
    /// Has VoiceOver say what each save ended in.
    let announcements: AnnouncementService

    var body: some View {
        if let entry = offered, let shown = selection, shown.entry.id == entry.id {
            TriggerPicker(selection: Binding { shown } set: { selection = $0 }, naming: $naming, announcements: announcements)
                .task(id: shown) {
                    await save(shown)
                }
        }
    }

    /// Saves the triggers `started` waits on, then shows what the save ended in, unless the screen
    /// went away or moved on meanwhile.
    private func save(_ started: TriggerSelection) async {
        guard let result = await started.outcome(log: log) else { return }
        guard !Task.isCancelled, var current = selection, current.compareExchange(expected: started, desired: result) else { return }
        selection = current
    }
}
