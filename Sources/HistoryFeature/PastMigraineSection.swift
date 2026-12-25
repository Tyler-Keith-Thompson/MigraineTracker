import DesignSystem
import SwiftUI

// Under the log's row rather than over the charts: it adds to the log, and the charts keep the top
// of the screen. A compact button, as wide as its words, as every action is that isn't a screen's one
// main one. The callout about the migraine it adds stands under it, where the person's eyes are once
// the sheet closes, rather than over a chart that may be scrolled away or not read. Rejected: a
// button in the pushed log (one more screen to reach it), and a date and time picker in the screen
// itself, which would put a second set of wheels beside the charts for the rare case.
/// "Add a past migraine" on the history screen, which opens a sheet for the date and time a migraine
/// started, then adds it; under it, once added, the callout that says so, with Undo and Change time,
/// and the toggles for what came before it.
struct PastMigraineSection<Panel: View>: View {
    /// What the screen says about the migraine added by date and time, or nil while it says nothing.
    let callout: AddedMigraineCallout?
    /// Whether a migraine can be added now: none is being saved or removed.
    let canAdd: Bool
    /// Opens the sheet.
    let open: () -> Void
    /// The toggles for what came before the migraine added by date and time.
    @ViewBuilder let panel: Panel
    @ScaledSpacing(.betweenItems) private var itemSpacing

    // Spelled out, as the private spacing would make the memberwise one private.
    init(callout: AddedMigraineCallout?, canAdd: Bool, open: @escaping () -> Void, @ViewBuilder panel: () -> Panel) {
        self.callout = callout
        self.canAdd = canAdd
        self.open = open
        self.panel = panel()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: itemSpacing) {
            Button(action: open) {
                Text("Add a past migraine")
            }
            .buttonStyle(.compact)
            .disabled(!canAdd)
            .accessibilityLabel("Add a past migraine")
            .accessibilityHint("Opens a picker for the day and time it started")
            .accessibilityIdentifier("addPastMigraine")
            if let callout {
                callout
            }
            panel
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
