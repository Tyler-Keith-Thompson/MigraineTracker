/// The person's iCloud account, as the app may use it.
package enum SyncAccount: Sendable, Hashable {
    /// Signed in, and the app may use it: `identifier` names the account, the same on every device
    /// signed in to it and for no other account, and says nothing else about it.
    case available(identifier: String)
    /// No iCloud account is signed in.
    case noAccount
    /// A restriction on the device, such as Screen Time, or the person, keeps the app from iCloud.
    case restricted
    /// The account can't be used for now, as while the person signs in again.
    case temporarilyUnavailable
}
