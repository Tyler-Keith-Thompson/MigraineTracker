import DependencyInjection
import Foundation
import Mockable

/// The Keychain's generic-password items for this module, one per account: the seam over the
/// Security framework's `SecItem` calls.
@Mockable
package protocol Keychain: Sendable {
    /// The bytes kept for `account`, or nil when there is no item for it.
    ///
    /// - Parameter account: The item's name.
    /// - Throws: ``KeychainError`` when the Keychain can't be read.
    func data(account: String) throws(KeychainError) -> Data?

    /// Keeps `data` for `account`, on this device only, readable once it has been unlocked after
    /// starting, never synced.
    ///
    /// - Parameters:
    ///   - data: The bytes to keep.
    ///   - account: The item's name.
    /// - Throws: ``KeychainError/duplicateItem`` when there is an item for `account` already,
    ///   which stays as it was, or another ``KeychainError`` when the Keychain can't be written.
    func add(_ data: Data, account: String) throws(KeychainError)
}

extension Container {
    // Unique: the conformer holds nothing; every call goes to the Keychain.
    /// The Keychain the data key store keeps its items in.
    package static let envelopeEncryptionKeychain = Factory { _Keychain() as Keychain }
}
