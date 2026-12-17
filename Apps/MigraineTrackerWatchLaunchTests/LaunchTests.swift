import Foundation
import Security
import Testing

// Runs inside the watch app (the test's host), so passing means the app installed and launched.
@Suite
struct LaunchTests {
    @Test("The watch app launches in the watch simulator")
    func launches() {
        let expectedBundleIdentifier = "io.github.tyler-keith-thompson.migrainetracker.watchkitapp"

        let actual = Bundle.main.bundleIdentifier

        #expect(actual == expectedBundleIdentifier)
    }

    @Test("The watch app embeds its widget extension, the complications")
    func embedsTheWidgetExtension() throws {
        let expected = ["io.github.tyler-keith-thompson.migrainetracker.watchkitapp.widget"]
        let plugIns = try #require(Bundle.main.builtInPlugInsURL)

        let actual = try FileManager.default
            .contentsOfDirectory(at: plugIns, includingPropertiesForKeys: nil)
            .compactMap { Bundle(url: $0)?.bundleIdentifier }

        #expect(actual == expected)
    }

    // Straight through the Security framework rather than WatchTransfer's seam: linking the module
    // into this bundle too would give the process two copies of its classes, the app's and the
    // bundle's. The simulator's build is entitled to the shared group (Apps/MigraineTrackerWatch's
    // Simulator.entitlements); without it the write fails with errSecMissingEntitlement, and the
    // complications would show "--". The item is removed afterwards, so the app's own report is left
    // alone.
    @Test("The watch app keeps and reads back an item in the Keychain group its widget shares")
    func keepsAnItemInTheSharedKeychainGroup() {
        let item: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "MigraineTrackerWatchLaunchTests",
            kSecAttrAccount: "launchCheck",
            kSecAttrAccessGroup: "SIMULATOR.io.github.tyler-keith-thompson.migrainetracker.shared",
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true
        ]
        let expected = Data("launch check".utf8)
        SecItemDelete(item as CFDictionary)
        defer { SecItemDelete(item as CFDictionary) }

        let added = SecItemAdd(item.merging([
            kSecValueData: expected,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]) { $1 } as CFDictionary, nil)
        var result: CFTypeRef?
        let read = SecItemCopyMatching(item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &result)
        let actual = result as? Data

        #expect(added == errSecSuccess)
        #expect(read == errSecSuccess)
        #expect(actual == expected)
    }
}
