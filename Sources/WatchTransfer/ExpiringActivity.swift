import DependencyInjection
import Foundation
import Mockable

/// Time the system gives the app to finish what it started once it leaves the front: the seam over
/// `ProcessInfo.performExpiringActivity(withReason:using:)`.
@Mockable
package protocol ExpiringActivity: Sendable {
    /// Calls `block` with `false` on a queue of the system's, and tries to keep the process running
    /// until it returns; calls it again with `true` when the time runs out first, or once, with `true`
    /// alone, when there is no time to give.
    ///
    /// Where nothing suspends the app soon after it leaves the front, `block` is never called.
    ///
    /// - Parameters:
    ///   - reason: What the time is for, for debugging.
    ///   - block: The work, on whose return the time ends. It may block its thread.
    func perform(reason: String, _ block: @escaping @Sendable (_ isExpired: Bool) -> Void)
}

struct _ExpiringActivity: ExpiringActivity {
    func perform(reason: String, _ block: @escaping @Sendable (_ isExpired: Bool) -> Void) {
        // The watch's alone: the recorder runs nowhere else, and the Mac has no such call.
        #if os(watchOS)
        ProcessInfo.processInfo.performExpiringActivity(withReason: reason, using: block)
        #endif
    }
}

extension Container {
    // Unique: the conformer holds nothing.
    /// The time the system gives the app to finish once it leaves the front.
    package static let expiringActivity = Factory { _ExpiringActivity() as ExpiringActivity }
}
