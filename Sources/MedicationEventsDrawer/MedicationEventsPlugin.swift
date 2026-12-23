import DebugDrawer
import SwiftUI

// The model holds the Health store and the clock with `@ConstructorInjected`, so the plugin
// resolves them as it is made, from the composition root. Rejected: a seam of the plugin's own for
// the read; the Health store already is the seam, and its medicationDoses(in:) returns the events
// before the Health service filters them, which is what the entry is for.
/// The debug drawer's Medication events entry: every medication dose event Apple Health returns for
/// the last 3 days, before the app filters them, each medication named only by a letter.
///
/// It reads when Refresh is tapped, and a read runs to its end whether or not the drawer stays
/// open. Make the plugin from the composition root, in debug builds only, so a release build links
/// none of it:
///
/// ```swift
/// #if DEBUG
///     DebugDrawer.shared.registerGlobal(MedicationEventsPlugin())
/// #endif
/// ```
public struct MedicationEventsPlugin: DebugDrawerPlugin {
    public let title = "Medication events"
    public let icon = "pills"

    /// The read and its events, shared by every copy of the plugin the drawer keeps.
    let model: MedicationEventsModel

    /// The plugin, reading the Health store `Container` resolves now, up to its migraine log
    /// clock's time.
    public init() {
        model = MedicationEventsModel()
    }

    public var body: some View {
        MedicationEventsView(model: model)
    }
}
