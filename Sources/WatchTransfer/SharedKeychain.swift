import DependencyInjection
import Foundation
import Mockable

// A seam of this module's own rather than EnvelopeEncryption's Keychain: that one keeps the data
// key, add-only so that two launches racing to make a key can't overwrite each other's, in the
// app's own Keychain group. This one replaces its item each time and keeps it in the group the
// watch app shares with its widget extension. Widening that seam with an access group and an
// update would give the data key a way to be overwritten or shared, and would make WatchTransfer
// depend on EnvelopeEncryption for a few lines of SecItem calls.
/// The generic-password items the watch app shares with its widget extension, one per account, in
/// the Keychain group both are entitled to: the seam over the Security framework's `SecItem` calls.
@Mockable
package protocol SharedKeychain: Sendable {
    /// The bytes kept for `account`, or nil when there is no item for it.
    ///
    /// - Parameter account: The item's name.
    /// - Throws: ``SharedKeychainError`` when the Keychain can't be read.
    func data(account: String) throws(SharedKeychainError) -> Data?

    /// Keeps `data` for `account` in place of what was kept before, on this device only, readable
    /// once it has been unlocked after starting, never synced.
    ///
    /// - Parameters:
    ///   - data: The bytes to keep.
    ///   - account: The item's name.
    /// - Throws: ``SharedKeychainError`` when the Keychain can't be written; what was kept before
    ///   stays.
    func set(_ data: Data, account: String) throws(SharedKeychainError)
}

extension Container {
    // Unique: the conformer holds nothing; every call goes to the Keychain.
    /// The Keychain group the watch app and its widget extension share.
    package static let watchTransferKeychain = Factory { _SharedKeychain() as SharedKeychain }
}
