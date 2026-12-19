#if os(iOS)
import EnvelopeEncryption
import Foundation
import Security
import Testing

// The real Keychain, through _Keychain, in the iOS simulator alone: the Keychain refuses a process
// with no application identifier, which tools/test_host's simulator entitlements give the host
// these run in, and which the Mac's unsigned test binary and the watch simulator's xctest agent
// lack. Each test keeps its items under a service of its own and removes them as it ends.
@Suite
struct KeychainTests {
    @Test func anItemAddedIsReadBack() throws {
        let service = "EnvelopeEncryptionTests.\(UUID().uuidString)"
        defer {
            SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
        }
        let sut = _Keychain(service: service)
        let expected = Data([1, 2, 3])
        try sut.add(expected, account: "dataKey")

        let actual = try sut.data(account: "dataKey")

        #expect(actual == expected)
    }

    @Test func anAccountWithNoItemReadsNil() throws {
        let service = "EnvelopeEncryptionTests.\(UUID().uuidString)"
        defer {
            SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
        }
        let sut = _Keychain(service: service)
        try sut.add(Data([1]), account: "dataKey")

        let actual = try sut.data(account: "deviceKey")

        #expect(actual == nil)
    }

    @Test func anItemUnderAnotherServiceIsNotRead() throws {
        let service = "EnvelopeEncryptionTests.\(UUID().uuidString)"
        let otherService = "EnvelopeEncryptionTests.\(UUID().uuidString)"
        defer {
            SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
            SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: otherService] as CFDictionary)
        }
        try _Keychain(service: otherService).add(Data([1]), account: "dataKey")
        let sut = _Keychain(service: service)

        let actual = try sut.data(account: "dataKey")

        #expect(actual == nil)
    }

    @Test func addingASecondItemForAnAccountThrowsDuplicateItemAndKeepsTheFirst() throws {
        let service = "EnvelopeEncryptionTests.\(UUID().uuidString)"
        defer {
            SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
        }
        let sut = _Keychain(service: service)
        let expected = Data([1, 2, 3])
        try sut.add(expected, account: "dataKey")
        let second = Data([4, 5, 6])

        #expect(throws: KeychainError.duplicateItem) {
            try sut.add(second, account: "dataKey")
        }

        let actual = try sut.data(account: "dataKey")
        #expect(actual == expected)
    }

    @Test func anItemAddedIsKeptAfterFirstUnlockOnThisDeviceOnlyAndNeverSynced() throws {
        let service = "EnvelopeEncryptionTests.\(UUID().uuidString)"
        defer {
            SecItemDelete(
                [
                    kSecClass: kSecClassGenericPassword,
                    kSecAttrService: service,
                    kSecAttrSynchronizable: kSecAttrSynchronizableAny
                ] as CFDictionary
            )
        }
        let sut = _Keychain(service: service)
        try sut.add(Data([1, 2, 3]), account: "dataKey")
        // Any item for the account, synced or not, so one kept synced would be found too.
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: "dataKey",
            kSecAttrSynchronizable: kSecAttrSynchronizableAny,
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        let attributes = try #require(result as? [CFString: Any])
        let expectedAccessibility = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        let expectedSynchronizable = false

        let actualAccessibility = attributes[kSecAttrAccessible] as? String
        let actualSynchronizable = (attributes[kSecAttrSynchronizable] as? NSNumber)?.boolValue

        #expect(status == errSecSuccess)
        #expect(actualAccessibility == expectedAccessibility)
        #expect(actualSynchronizable == expectedSynchronizable)
    }
}
#endif
