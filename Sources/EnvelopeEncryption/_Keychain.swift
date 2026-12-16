import Foundation
import os
import Security

// After first unlock, this device only: background refresh (D6) opens the history while the
// phone is locked, which `WhenUnlocked` would refuse, and `ThisDeviceOnly` keeps the items out of
// backups restored to another device and out of iCloud Keychain. Never synchronizable: a second
// device gets the data key wrapped to its own X-Wing key (MT-28, MT-29), not a synced copy.
// The data protection keychain on macOS too, where the file-based keychain would ignore the
// accessibility class.
// No test runs this against the real Keychain: the Keychain refuses a process with no application
// identifier (errSecMissingEntitlement), which an unsigned test binary on the Mac and Bazel's
// simulator test host both are; the device build takes one from its provisioning profile. The
// dictionaries the calls pass are built by `readQuery(account:)` and `addition(of:account:)`,
// which tests check value by value; they are `package` for that, as the type is.
package struct _Keychain: Keychain {
    private static let logger = Logger(subsystem: "EnvelopeEncryption", category: "_Keychain")

    package func data(account: String) throws(KeychainError) -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(Self.readQuery(account: account) as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            return result as? Data
        case errSecItemNotFound:
            return nil
        default:
            Self.logger.error("Reading a Keychain item failed: \(status, privacy: .public)")
            throw KeychainError(status)
        }
    }

    package func add(_ data: Data, account: String) throws(KeychainError) {
        let status = SecItemAdd(Self.addition(of: data, account: account) as CFDictionary, nil)
        guard status == errSecSuccess else {
            Self.logger.error("Adding a Keychain item failed: \(status, privacy: .public)")
            throw KeychainError(status)
        }
    }

    /// The query `SecItemCopyMatching` is given to read the bytes kept for `account`.
    ///
    /// - Parameter account: The item's name.
    /// - Returns: The item's attributes, asking for its data and one match.
    package static func readQuery(account: String) -> [CFString: Any] {
        item(account: account).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
    }

    /// The attributes `SecItemAdd` is given to keep `data` for `account`.
    ///
    /// - Parameters:
    ///   - data: The bytes to keep.
    ///   - account: The item's name.
    /// - Returns: The item's attributes, with its data and its accessibility class.
    package static func addition(of data: Data, account: String) -> [CFString: Any] {
        item(account: account).merging([
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]) { $1 }
    }
}

extension _Keychain {
    /// The service every item of this module is kept under.
    fileprivate static let service = "EnvelopeEncryption"

    /// The attributes that name the item for `account`, on this device alone.
    fileprivate static func item(account: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true
        ]
    }
}
