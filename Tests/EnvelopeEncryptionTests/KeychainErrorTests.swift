import EnvelopeEncryption
import Security
import Testing

// What each Security framework status means to the Keychain seam's callers.
@Suite
struct KeychainErrorTests {
    @Test func aDuplicateItemStatusIsDuplicateItem() {
        let expected = KeychainError.duplicateItem

        let actual = KeychainError(errSecDuplicateItem)

        #expect(actual == expected)
    }

    @Test func anInteractionNotAllowedStatusIsInteractionNotAllowed() {
        let expected = KeychainError.interactionNotAllowed

        let actual = KeychainError(errSecInteractionNotAllowed)

        #expect(actual == expected)
    }

    @Test(arguments: [errSecParam, errSecAuthFailed, errSecNotAvailable, errSecMissingEntitlement, errSecDecode])
    func anyOtherStatusIsFailure(_ status: OSStatus) {
        let expected = KeychainError.failure

        let actual = KeychainError(status)

        #expect(actual == expected)
    }
}
