import SwiftData

// The model actor is made here, inside this actor's isolation, and not where the store is made.
// The factory runs wherever the store is first resolved, which is the main thread for a view's
// @ConstructorInjected, and a ModelContext made on the main thread does its work on the main queue,
// so every save and fetch would hold up the UI. A plain actor's methods never run on the main
// thread, so neither does the context made in one. It is made once and shared by every call, so
// reads and writes still go through one context in turn, which a failed save's rollback relies on.
// No test pins the thread: the context's queue can't be seen from outside without a hook added for
// tests, which AGENTS.md rules out, and timing the main thread wouldn't be deterministic.
/// Makes the store's one model actor on first use, off the main thread.
actor PressureHistoryModelActorHandle {
    private let modelContainer: ModelContainer
    private var made: PressureHistoryModelActor?

    /// A handle over `modelContainer`, which makes no model actor until one is asked for.
    init(_ modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    /// The store's model actor, made on the first call and returned by every later one.
    func modelActor() -> PressureHistoryModelActor {
        if let made { return made }
        let modelActor = PressureHistoryModelActor(modelContainer: modelContainer)
        made = modelActor
        return modelActor
    }
}
