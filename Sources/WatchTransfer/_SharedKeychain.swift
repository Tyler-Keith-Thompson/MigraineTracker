import Foundation
import os
import Security

// After first unlock, this device only: the complications draw while the watch is locked, which
// `WhenUnlocked` would refuse, and `ThisDeviceOnly` keeps the item out of backups and iCloud
// Keychain. The data protection keychain, as on macOS the file-based one would ignore the class.
//
// The group is named with the team's prefix, which only the signed build knows: the device build's
// entitlements take it from the provisioning profile (`$(AppIdentifierPrefix)`), and the simulator's
// name `SIMULATOR`. Rather than write it into Info.plist too (rules_apple substitutes the prefix in
// entitlements alone) the prefix is read from the process's own default group: an item added
// without a group lands in the first group the process is entitled to, `<prefix>.<bundle id>`, and
// the Keychain reports it. That probe item, which holds no data, stays in the process's own group, so
// later calls find it rather than add another.
//
// No test runs this against the real Keychain: the Keychain refuses a process with no application
// identifier (errSecMissingEntitlement), which an unsigned test binary on the Mac and Bazel's
// simulator test host both are. The watch app's launch check (Apps/MigraineTrackerWatchLaunchTests)
// shows the app's build can keep an item in the shared group. The dictionaries the calls pass are
// built by the static functions below, which tests check value by value; they are `package` for
// that, as the type is.
package struct _SharedKeychain: SharedKeychain {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "_SharedKeychain")

    package func data(account: String) throws(SharedKeychainError) -> Data? {
        let group = try Self.sharedAccessGroup()
        var result: CFTypeRef?
        let status = SecItemCopyMatching(Self.readQuery(account: account, accessGroup: group) as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            return result as? Data
        case errSecItemNotFound:
            return nil
        default:
            Self.logger.error("Reading a shared Keychain item failed: \(status, privacy: .public)")
            throw SharedKeychainError(status)
        }
    }

    package func set(_ data: Data, account: String) throws(SharedKeychainError) {
        let group = try Self.sharedAccessGroup()
        let query = Self.item(account: account, accessGroup: group) as CFDictionary
        let changes = Self.update(to: data) as CFDictionary
        var status = SecItemUpdate(query, changes)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.addition(of: data, account: account, accessGroup: group) as CFDictionary, nil)
            // Another process added it between the two calls: replace what it added.
            if status == errSecDuplicateItem {
                status = SecItemUpdate(query, changes)
            }
        }
        guard status == errSecSuccess else {
            Self.logger.error("Writing a shared Keychain item failed: \(status, privacy: .public)")
            throw SharedKeychainError(status)
        }
    }

    /// The group the watch app and its widget extension share, named with the process's own prefix.
    ///
    /// - Throws: ``SharedKeychainError`` when the process's default group can't be read.
    package static func sharedAccessGroup() throws(SharedKeychainError) -> String {
        var result: CFTypeRef?
        var status = SecItemCopyMatching(probeQuery() as CFDictionary, &result)
        if status == errSecItemNotFound {
            status = SecItemAdd(probeAddition() as CFDictionary, &result)
        }
        guard status == errSecSuccess else {
            logger.error("Reading the Keychain's default group failed: \(status, privacy: .public)")
            throw SharedKeychainError(status)
        }
        guard let attributes = result as? [String: Any],
              let defaultGroup = attributes[kSecAttrAccessGroup as String] as? String,
              let prefix = prefix(ofAccessGroup: defaultGroup)
        else { throw .failure }
        return sharedAccessGroup(prefix: prefix)
    }

    /// The prefix a Keychain group is named with: the part before its first dot.
    ///
    /// - Parameter group: A group the process is entitled to, `<prefix>.<identifier>`.
    /// - Returns: The prefix, or nil when the name has no dot or nothing before it.
    package static func prefix(ofAccessGroup group: String) -> String? {
        guard let dot = group.firstIndex(of: "."), dot != group.startIndex else { return nil }
        return String(group[..<dot])
    }

    /// The shared group named with `prefix`.
    ///
    /// - Parameter prefix: The team's prefix, or `SIMULATOR` in the simulator.
    /// - Returns: `<prefix>.<the shared group's identifier>`.
    package static func sharedAccessGroup(prefix: String) -> String {
        "\(prefix).\(sharedGroupIdentifier)"
    }

    /// The query `SecItemCopyMatching` is given to read the bytes kept for `account`.
    ///
    /// - Parameters:
    ///   - account: The item's name.
    ///   - accessGroup: The shared group.
    /// - Returns: The item's attributes, asking for its data and one match.
    package static func readQuery(account: String, accessGroup: String) -> [CFString: Any] {
        item(account: account, accessGroup: accessGroup)
            .merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
    }

    /// The attributes `SecItemUpdate` is given to replace an item's bytes with `data`.
    ///
    /// - Parameter data: The bytes to keep.
    /// - Returns: The data, and the accessibility class, so an item kept under another moves to it.
    package static func update(to data: Data) -> [CFString: Any] {
        [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
    }

    /// The attributes `SecItemAdd` is given to keep `data` for `account`.
    ///
    /// - Parameters:
    ///   - data: The bytes to keep.
    ///   - account: The item's name.
    ///   - accessGroup: The shared group.
    /// - Returns: The item's attributes, with its data and its accessibility class.
    package static func addition(of data: Data, account: String, accessGroup: String) -> [CFString: Any] {
        item(account: account, accessGroup: accessGroup).merging(update(to: data)) { $1 }
    }

    /// The attributes that name the item for `account` in the shared group, on this device alone.
    ///
    /// - Parameters:
    ///   - account: The item's name.
    ///   - accessGroup: The shared group.
    /// - Returns: The item's class, service, account and group, unsynced, in the data protection
    ///   keychain.
    package static func item(account: String, accessGroup: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrAccessGroup: accessGroup,
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true
        ]
    }

    /// The query `SecItemCopyMatching` is given to find the probe item, in any group.
    ///
    /// - Returns: The probe's attributes, asking for its attributes and one match.
    package static func probeQuery() -> [CFString: Any] {
        probe().merging([kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
    }

    /// The attributes `SecItemAdd` is given to add the probe item, in the process's default group.
    ///
    /// - Returns: The probe's attributes, with its accessibility class, asking for its attributes.
    package static func probeAddition() -> [CFString: Any] {
        probe().merging([
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecReturnAttributes: true
        ]) { $1 }
    }
}

extension _SharedKeychain {
    /// The service every shared item of this module is kept under.
    fileprivate static let service = "WatchTransfer"

    // Named in the watch app's and the widget extension's entitlements too, after their prefix:
    // change all four files together.
    /// The shared group's name after the prefix.
    fileprivate static let sharedGroupIdentifier = "io.github.tyler-keith-thompson.migrainetracker.shared"

    /// The attributes that name the probe item, in whichever group holds it.
    fileprivate static func probe() -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: "accessGroupProbe",
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true
        ]
    }
}
