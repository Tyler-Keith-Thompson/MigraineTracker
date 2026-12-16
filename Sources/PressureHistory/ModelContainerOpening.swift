import SwiftData
import Synchronization

extension ModelContainer {
    // SwiftData can crash (`_generateTriggerSQL` writing an unguarded dictionary) when two
    // containers for the same model open at once, as parallel tests do. The app opens one
    // container per store, so a process-wide lock costs it nothing. A Mutex rather than an actor:
    // opening is synchronous and callers aren't async. The sealing migration's Core Data write
    // takes it too, since it opens a store of the same model.
    static let opening = Mutex(())

    /// Opens a container for `models`, one container at a time in this process.
    ///
    /// - Throws: Whatever `ModelContainer(for:configurations:)` throws.
    static func opened(
        for models: [any PersistentModel.Type],
        configuration: ModelConfiguration
    ) throws -> ModelContainer {
        try opening.withLock { _ in try ModelContainer(for: Schema(models), configurations: configuration) }
    }
}
