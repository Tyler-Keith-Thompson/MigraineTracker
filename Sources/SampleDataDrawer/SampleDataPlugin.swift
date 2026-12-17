import DebugDrawer
import SwiftUI

// The model holds the stores and the clock with `@ConstructorInjected`, so the plugin resolves them
// as it is made: the composition root makes it after registering the stores on disk. Rejected: a
// seam of the plugin's own for "seed" and "clear"; the stores already are the seams.
/// The debug drawer's Sample Data entries: one that seeds the pressure history and the migraine log
/// with a ``/SampleData/SampleWeek`` ending now, and one that clears both, each after asking.
///
/// A seeding or clearing runs to its end once confirmed, whether or not the drawer stays open. Make
/// the plugin from the composition root after it registers the stores, in debug builds only, so a
/// release build links none of it:
///
/// ```swift
/// #if DEBUG
///     DebugDrawer.shared.registerGlobal(SampleDataPlugin())
/// #endif
/// ```
public struct SampleDataPlugin: DebugDrawerPlugin {
    public let title = "Sample Data"
    public let icon = "chart.line.downtrend.xyaxis"

    /// The jobs and their status, shared by every copy of the plugin the drawer keeps.
    let model: SampleDataModel

    /// The plugin, seeding and clearing the stores `Container` resolves now, with weeks ending at
    /// its migraine log clock's time.
    public init() {
        model = SampleDataModel()
    }

    public var body: some View {
        SampleDataView(model: model)
    }
}
