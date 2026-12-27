import DependencyInjection
import Mockable
#if canImport(UIKit) && os(iOS)
    import UIKit
#endif

/// Whether the device is locked, when anyone near it can talk to Siri.
@Mockable
protocol DeviceLock: Sendable {
    /// Whether the device is locked now; `true` too when that can't be told.
    func isLocked() async -> Bool
}

// iOS tells an app of the lock only through its protected data: the files of the class
// NSFileProtectionComplete, whose key the system drops once the device is locked. What follows, from
// Apple's documentation of that class, none of it checked on a device:
// - The key goes about 10 seconds after the lock, so until then the device still counts as unlocked, and
//   longer when the person set the passcode to be asked for only some minutes after it.
// - With no passcode there is no key to drop, so it never counts as locked. Anyone can open the app then.
// - Before the first unlock after a restart the key isn't there yet, so it counts as locked.
// - It is the system's state rather than the app's, so it should hold in a process started in the
//   background. One that answers "unavailable" too early counts as locked, which gives nothing away.
// Rejected: LocalAuthentication, which can ask the person to unlock but not say whether they have; and
// an intent of its own for each policy, as Siri picks the intent by its phrase, not by the lock.
struct _DeviceLock: DeviceLock {
    // On the main actor, whose first turn comes once the application exists: in a process started for an
    // intent, the app's `init()`, which opens the intents' gate, runs before it does.
    @MainActor
    func isLocked() async -> Bool {
        #if canImport(UIKit) && os(iOS)
            !UIApplication.shared.isProtectedDataAvailable
        #else
            true
        #endif
    }
}

extension Container {
    // Unique: it holds nothing.
    /// Whether the device is locked.
    static let deviceLock = Factory { _DeviceLock() as DeviceLock }
}
