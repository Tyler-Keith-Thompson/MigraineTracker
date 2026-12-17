import Security
import Testing
import WatchTransfer

// What each Security framework status means to the shared Keychain seam's callers.
@Suite
struct SharedKeychainErrorTests {
    @Test func anInteractionNotAllowedStatusIsInteractionNotAllowed() {
        let expected = SharedKeychainError.interactionNotAllowed

        let actual = SharedKeychainError(errSecInteractionNotAllowed)

        #expect(actual == expected)
    }

    @Test func aMissingEntitlementStatusIsMissingEntitlement() {
        let expected = SharedKeychainError.missingEntitlement

        let actual = SharedKeychainError(errSecMissingEntitlement)

        #expect(actual == expected)
    }

    @Test(arguments: [errSecParam, errSecAuthFailed, errSecNotAvailable, errSecDuplicateItem, errSecDecode])
    func anyOtherStatusIsFailure(_ status: OSStatus) {
        let expected = SharedKeychainError.failure

        let actual = SharedKeychainError(status)

        #expect(actual == expected)
    }
}
