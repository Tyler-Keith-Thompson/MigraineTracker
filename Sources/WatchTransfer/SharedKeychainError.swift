import Security

// EnvelopeEncryption's KeychainError says much the same; it is repeated here rather than shared, as
// sharing it would make this module depend on that one for an enum.
/// Why the Keychain refused a read or a write of a shared item.
package enum SharedKeychainError: Error, Sendable, Hashable {
    /// The item can't be reached until the device is unlocked for the first time since it started.
    case interactionNotAllowed
    /// The process isn't entitled to the shared Keychain group.
    case missingEntitlement
    /// Any other failure.
    case failure

    /// The error a Keychain call's `status` means.
    ///
    /// - Parameter status: A status other than `errSecSuccess` and `errSecItemNotFound`, which
    ///   aren't failures.
    package init(_ status: OSStatus) {
        switch status {
        case errSecInteractionNotAllowed: self = .interactionNotAllowed
        case errSecMissingEntitlement: self = .missingEntitlement
        default: self = .failure
        }
    }
}
