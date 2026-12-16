import Security

/// Why the Keychain refused a read or a write.
package enum KeychainError: Error, Sendable, Hashable {
    /// An item for the account is already there.
    case duplicateItem
    /// The item can't be reached until the device is unlocked for the first time since it started.
    case interactionNotAllowed
    /// Any other failure.
    case failure

    /// The error a Keychain call's `status` means.
    ///
    /// - Parameter status: A status other than `errSecSuccess` and `errSecItemNotFound`, which
    ///   aren't failures.
    package init(_ status: OSStatus) {
        switch status {
        case errSecDuplicateItem: self = .duplicateItem
        case errSecInteractionNotAllowed: self = .interactionNotAllowed
        default: self = .failure
        }
    }
}
