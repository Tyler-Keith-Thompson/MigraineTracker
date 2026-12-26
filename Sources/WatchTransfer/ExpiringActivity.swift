import DependencyInjection
import Foundation
import Mockable

/// Time the system gives the app to finish what it started once it leaves the front, or while it runs
/// in the background: the seam over
/// `ProcessInfo.performExpiringActivity(withReason:using:)`.
@Mockable
package protocol ExpiringActivity: Sendable {
    /// Calls `block` with `false` on a queue of the system's, and tries to keep the process running
    /// until it returns; calls it again with `true` when the time runs out first, or once, with `true`
    /// alone, when there is no time to give.
    ///
    /// On the Mac, where nothing suspends the app, `block` is never called.
    ///
    /// - Parameters:
    ///   - reason: What the time is for, for debugging.
    ///   - block: The work, on whose return the time ends. It may block its thread.
    func perform(reason: String, _ block: @escaping @Sendable (_ isExpired: Bool) -> Void)
}

struct _ExpiringActivity: ExpiringActivity {
    func perform(reason: String, _ block: @escaping @Sendable (_ isExpired: Bool) -> Void) {
        // The Mac has no such call.
        #if os(iOS) || os(watchOS)
        ProcessInfo.processInfo.performExpiringActivity(withReason: reason, using: block)
        #endif
    }
}

extension Container {
    // Unique: the conformer holds nothing.
    /// The time the system gives the app to finish in the background.
    package static let expiringActivity = Factory { _ExpiringActivity() as ExpiringActivity }
}
