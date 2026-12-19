import EnvelopeEncryption
import Foundation
import Security
import Testing

// The dictionaries the Keychain seam hands the Security framework, checked value by value without
// reaching the Keychain itself: this device only, after first unlock, never synced, in the data
// protection keychain.
@Suite
struct KeychainQueryTests {
    @Test func anItemIsAddedAfterFirstUnlockOnThisDeviceOnlyUnsyncedInTheDataProtectionKeychain() {
        let data = Data([1, 2, 3])
        let expected: NSDictionary = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "EnvelopeEncryption",
            kSecAttrAccount: "dataKey",
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let actual = _Keychain().addition(of: data, account: "dataKey") as NSDictionary

        #expect(actual == expected)
    }

    @Test func anItemIsReadUnsyncedFromTheDataProtectionKeychainOneMatchWithItsData() {
        let expected: NSDictionary = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "EnvelopeEncryption",
            kSecAttrAccount: "deviceKey",
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]

        let actual = _Keychain().readQuery(account: "deviceKey") as NSDictionary

        #expect(actual == expected)
    }

    @Test func anItemIsNamedByTheServiceTheKeychainWasGiven() {
        let service = "EnvelopeEncryptionTests.service"
        let expected: NSDictionary = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: "deviceKey",
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]

        let actual = _Keychain(service: service).readQuery(account: "deviceKey") as NSDictionary

        #expect(actual == expected)
    }
}
