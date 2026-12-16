import EnvelopeEncryption
import Foundation
import Testing

// AES-256-GCM sealing under a data key. The crypto is CryptoKit's own, run for real.
@Suite
struct DataKeyTests {
    @Test func aSealedMessageOpensWithTheSameKeyAndAuthenticatedData() throws {
        let sut = DataKey()
        let message = Data("101.325 kPa".utf8)
        let authenticatedData = Data("hour 472000".utf8)
        let expected = message

        let actual = try sut.open(try sut.seal(message, authenticating: authenticatedData), authenticating: authenticatedData)

        #expect(actual == expected)
    }

    @Test func anEmptyMessageSealsAndOpens() throws {
        let sut = DataKey()
        let message = Data()
        let expected = message

        let actual = try sut.open(try sut.seal(message, authenticating: Data()), authenticating: Data())

        #expect(actual == expected)
    }

    @Test func aSealedMessageHoldsTheNonceCiphertextAndTagAndNoneOfTheMessage() throws {
        let sut = DataKey()
        let message = Data("101.325 kPa at 47.61, -122.33".utf8)
        let expectedCount = 12 + message.count + 16

        let actual = try sut.seal(message, authenticating: Data())

        #expect(actual.count == expectedCount)
        #expect(actual.range(of: message) == nil)
    }

    @Test func sealingTheSameMessageTwiceGivesDifferentBytes() throws {
        let sut = DataKey()
        let message = Data("101.325".utf8)

        let first = try sut.seal(message, authenticating: Data())
        let second = try sut.seal(message, authenticating: Data())

        #expect(first != second)
    }

    @Test func aMessageSealedUnderAnotherKeyThrowsCannotOpen() throws {
        let sealer = DataKey()
        let sut = DataKey()
        let sealed = try sealer.seal(Data("101.325".utf8), authenticating: Data())
        let expected = SealingError.cannotOpen

        let actual = #expect(throws: SealingError.self) { try sut.open(sealed, authenticating: Data()) }

        #expect(actual == expected)
    }

    @Test func aMessageOpenedWithOtherAuthenticatedDataThrowsCannotOpen() throws {
        let sut = DataKey()
        let sealed = try sut.seal(Data("101.325".utf8), authenticating: Data("hour 1".utf8))
        let expected = SealingError.cannotOpen

        let actual = #expect(throws: SealingError.self) { try sut.open(sealed, authenticating: Data("hour 2".utf8)) }

        #expect(actual == expected)
    }

    @Test func aSealedMessageWithABitFlippedThrowsCannotOpen() throws {
        let sut = DataKey()
        var sealed = try sut.seal(Data("101.325".utf8), authenticating: Data())
        sealed[sealed.startIndex + 14] ^= 0x80
        let tampered = sealed
        let expected = SealingError.cannotOpen

        let actual = #expect(throws: SealingError.self) { try sut.open(tampered, authenticating: Data()) }

        #expect(actual == expected)
    }

    @Test func bytesTooShortToBeASealedMessageThrowCannotOpen() {
        let sut = DataKey()
        let notSealed = Data(repeating: 0, count: 11)
        let expected = SealingError.cannotOpen

        let actual = #expect(throws: SealingError.self) { try sut.open(notSealed, authenticating: Data()) }

        #expect(actual == expected)
    }

    @Test func aKeysIdentifierIsSixteenBytesAndTheSameEachTime() {
        let sut = DataKey()
        let expectedCount = 16

        let first = sut.identifier
        let second = sut.identifier

        #expect(first.count == expectedCount)
        #expect(first == second)
    }

    @Test func twoNewKeysDifferAndHaveDifferentIdentifiers() {
        let first = DataKey()
        let second = DataKey()

        #expect(first != second)
        #expect(first.identifier != second.identifier)
    }
}
