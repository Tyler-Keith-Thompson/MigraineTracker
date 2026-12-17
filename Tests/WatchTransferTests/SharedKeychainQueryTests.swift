import Foundation
import Security
import Testing
import WatchTransfer

// The dictionaries the shared Keychain seam hands the Security framework, checked value by value
// without reaching the Keychain itself: in the group the watch app shares with its widget
// extension, this device only, after first unlock, never synced, in the data protection keychain.
@Suite
struct SharedKeychainQueryTests {
    @Test func anItemIsAddedToTheSharedGroupAfterFirstUnlockOnThisDeviceOnlyUnsyncedInTheDataProtectionKeychain() {
        let data = Data([1, 2, 3])
        let expected: NSDictionary = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "WatchTransfer",
            kSecAttrAccount: "pressureReport",
            kSecAttrAccessGroup: "TEAM123456.io.github.tyler-keith-thompson.migrainetracker.shared",
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let actual = _SharedKeychain.addition(
            of: data,
            account: "pressureReport",
            accessGroup: "TEAM123456.io.github.tyler-keith-thompson.migrainetracker.shared"
        ) as NSDictionary

        #expect(actual == expected)
    }

    @Test func anItemIsReadFromTheSharedGroupUnsyncedFromTheDataProtectionKeychainOneMatchWithItsData() {
        let expected: NSDictionary = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "WatchTransfer",
            kSecAttrAccount: "pressureReport",
            kSecAttrAccessGroup: "SIMULATOR.io.github.tyler-keith-thompson.migrainetracker.shared",
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]

        let actual = _SharedKeychain.readQuery(
            account: "pressureReport",
            accessGroup: "SIMULATOR.io.github.tyler-keith-thompson.migrainetracker.shared"
        ) as NSDictionary

        #expect(actual == expected)
    }

    @Test func anItemIsReplacedByItsNameInTheSharedGroup() {
        let expected: NSDictionary = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "WatchTransfer",
            kSecAttrAccount: "pressureReport",
            kSecAttrAccessGroup: "TEAM123456.io.github.tyler-keith-thompson.migrainetracker.shared",
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true
        ]

        let actual = _SharedKeychain.item(
            account: "pressureReport",
            accessGroup: "TEAM123456.io.github.tyler-keith-thompson.migrainetracker.shared"
        ) as NSDictionary

        #expect(actual == expected)
    }

    @Test func aReplacedItemTakesTheNewDataAfterFirstUnlockOnThisDeviceOnly() {
        let data = Data([4, 5, 6])
        let expected: NSDictionary = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let actual = _SharedKeychain.update(to: data) as NSDictionary

        #expect(actual == expected)
    }

    @Test func theProbeIsFoundInAnyGroupWithItsAttributes() {
        let expected: NSDictionary = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "WatchTransfer",
            kSecAttrAccount: "accessGroupProbe",
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]

        let actual = _SharedKeychain.probeQuery() as NSDictionary

        #expect(actual == expected)
    }

    @Test func theProbeIsAddedToTheDefaultGroupAfterFirstUnlockOnThisDeviceOnlyWithItsAttributes() {
        let expected: NSDictionary = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "WatchTransfer",
            kSecAttrAccount: "accessGroupProbe",
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecReturnAttributes: true
        ]

        let actual = _SharedKeychain.probeAddition() as NSDictionary

        #expect(actual == expected)
    }

    @Test func theSharedGroupIsNamedWithThePrefix() {
        let expected = "TEAM123456.io.github.tyler-keith-thompson.migrainetracker.shared"

        let actual = _SharedKeychain.sharedAccessGroup(prefix: "TEAM123456")

        #expect(actual == expected)
    }

    @Test(arguments: [
        ("TEAM123456.io.github.tyler-keith-thompson.migrainetracker.watchkitapp", "TEAM123456"),
        ("SIMULATOR.io.github.tyler-keith-thompson.migrainetracker.watchkitapp.widget", "SIMULATOR"),
        ("A.b", "A")
    ])
    func thePrefixIsTheNameBeforeItsFirstDot(_ group: String, _ expected: String) {
        let actual = _SharedKeychain.prefix(ofAccessGroup: group)

        #expect(actual == expected)
    }

    @Test(arguments: ["", "TEAM123456", ".io.github.tyler-keith-thompson.migrainetracker"])
    func aNameWithNoPrefixHasNone(_ group: String) {
        let actual = _SharedKeychain.prefix(ofAccessGroup: group)

        #expect(actual == nil)
    }
}
