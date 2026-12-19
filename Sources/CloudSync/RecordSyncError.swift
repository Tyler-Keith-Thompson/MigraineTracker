/// Why the person's private iCloud database couldn't be reached, read or written.
package enum RecordSyncError: Error, Sendable, Hashable {
    /// iCloud couldn't be reached, or is busy: a later pass tries again.
    case networkFailure
    /// The person's iCloud storage is full.
    case quotaExceeded
    /// The person isn't signed in to iCloud, or hasn't let the app use it, any more.
    case notAuthenticated
    /// The person is signed in, but iCloud can't be used from this device for now, as while they
    /// enter their password again: a later pass tries again.
    case accountTemporarilyUnavailable
    /// The iCloud account changed while the sync ran: what it fetched may be another account's, so
    /// it is dropped.
    case accountChanged
    /// The call was cancelled, by its caller or by iCloud: not a failure.
    case cancelled
    /// Anything else.
    case failure
}
