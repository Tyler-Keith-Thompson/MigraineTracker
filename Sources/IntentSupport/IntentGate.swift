import Afluent
import DependencyInjection

// The system can run an intent in a process it starts in the background, with no scene, as soon as the
// app connects to it, which nothing documents as being after the app's `init()`. An intent that
// resolved the log before the app registered the one on disk would log to memory, say so, and lose the
// entry, and the store it resolved could stay cached. Rejected: AppIntents' own `@Dependency`, which
// waits for its registration the same way, but keeps a second container beside the project's.
/// What every intent waits at before it resolves a store, until the app has registered the ones it
/// keeps on disk.
///
/// ```swift
/// Container.migraineLogStore.register { … }
/// Container.intentGate().open()
/// ```
public struct IntentGate: Sendable {
    private let isOpen = CurrentValueSubject(false)

    init() {}

    /// Lets every intent through, those waiting and those still to come. The app calls it once it has
    /// registered its stores.
    public func open() {
        isOpen.send(true)
    }

    /// Returns once the gate is open.
    ///
    /// - Throws: `CancellationError` when the task is cancelled first.
    package func waitUntilOpen() async throws {
        for try await isOpen in isOpen where isOpen {
            return
        }
        // The subject never completes, so the values end only because the task was cancelled.
        throw CancellationError()
    }
}

extension Container {
    // Cached: the app opens the one gate every intent waits at.
    /// The gate the app's intents wait at until its stores are registered.
    public static let intentGate = Factory(scope: .cached) { IntentGate() }
}
