/// Why a pass of key sharing stopped.
public enum KeySharingError: Error, Sendable, Hashable {
    /// An envelope addressed to this device didn't open with its key, was bound to another device
    /// or another key than its record names, or held another key than it names. Nothing from it is
    /// kept, and no key is made in its place.
    case envelopeRejected
    /// iCloud couldn't be reached, or is busy: a later pass tries again.
    case networkFailure
    /// The person's iCloud storage is full.
    case quotaExceeded
    /// The person isn't signed in to iCloud, or hasn't let the app use it, any more.
    case notAuthenticated
    /// The zone the keys are kept in went while the pass ran, as when the person deletes the app's
    /// iCloud data: the next pass makes it again.
    case zoneMissing
    /// This device's keys couldn't be read or kept: before the first unlock after a restart, say.
    case dataKeyUnavailable
    /// The pass took longer than its bound and was stopped where it stood; the creation gate is as
    /// it was, and a later pass picks up from there.
    case timedOut
    /// The pass was cancelled, by its caller or by iCloud: not a failure. The creation gate is as
    /// it was. ``DataKeySharing/run()``'s work throws it as `CancellationError`.
    case cancelled
    /// Anything else.
    case failure
}
