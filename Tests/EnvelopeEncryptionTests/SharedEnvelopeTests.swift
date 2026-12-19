import CryptoKit
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineTrackerTestSupport
import Mockable
import Testing

// A data key carried from one device to another: sealed by DataKey to the receiving device's
// public key, opened by that device's real store, each device's Keychain a mock keeping its items
// in a KeychainItems (MigraineTrackerTestSupport). One store is resolved per device, each after its
// own Keychain is registered.
@Suite
struct SharedEnvelopeTests {
    @Test func anEnvelopeSealedToADevicesKeyOpensThereToTheSameKey() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            let key = DataKey()
            let authenticatedData = Data("device and key".utf8)
            let envelope = try key.envelope(to: sut.devicePublicKey(), authenticating: authenticatedData)
            let expected = key.identifier

            let actual = try sut.unwrap(envelope, authenticating: authenticatedData).identifier

            #expect(actual == expected)
        }
    }

    @Test func openingAnEnvelopeKeepsNoKey() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            let envelope = try DataKey().envelope(to: sut.devicePublicKey(), authenticating: Data())
            let expected = ["deviceKey"]

            _ = try sut.unwrap(envelope, authenticating: Data())
            let actual = items.accounts

            #expect(actual == expected)
        }
    }

    @Test func theDevicePublicKeyIsAnXWingKeyAndTheSameEachTimeAndItsKeyIsKeptOnce() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            // ML-KEM-768's 1,184 bytes and X25519's 32.
            let expectedCount = 1_216

            let first = try sut.devicePublicKey()
            let second = try sut.devicePublicKey()

            #expect(first.count == expectedCount)
            #expect(first == second)
            let seed = try #require(items["deviceKey"])
            #expect(try XWingMLKEM768X25519.PrivateKey(seedRepresentation: seed, publicKey: nil).publicKey.rawRepresentation == first)
            verify(keychain).add(.any, account: .value("deviceKey")).called(.once)
        }
    }

    @Test func anEnvelopeCheckedAgainstOtherAuthenticatedDataThrowsCannotUnwrap() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            let envelope = try DataKey().envelope(to: sut.devicePublicKey(), authenticating: Data("this device".utf8))
            let expected = DataKeyError.cannotUnwrap

            let actual = #expect(throws: DataKeyError.self) { try sut.unwrap(envelope, authenticating: Data("another device".utf8)) }

            #expect(actual == expected)
        }
    }

    @Test func anEnvelopeSealedToAnotherDevicesKeyThrowsCannotUnwrap() throws {
        try withTestContainer {
            let otherItems = KeychainItems()
            let other = MockKeychain()
            given(other)
                .data(account: .any).willProduce { account in otherItems[account] }
                .add(.any, account: .any).willProduce { data, account in otherItems[account] = data }
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            Container.envelopeEncryptionKeychain.register { other }
            let otherPublicKey = try Container.dataKeyStore().devicePublicKey()
            Container.envelopeEncryptionKeychain.register { keychain }
            let sut = Container.dataKeyStore()
            _ = try sut.devicePublicKey()
            let envelope = try DataKey().envelope(to: otherPublicKey, authenticating: Data())
            let expected = DataKeyError.cannotUnwrap

            let actual = #expect(throws: DataKeyError.self) { try sut.unwrap(envelope, authenticating: Data()) }

            #expect(actual == expected)
        }
    }

    // The version byte, a byte of the encapsulated key, and the last byte of the ciphertext.
    @Test(arguments: [0, 1, 1_120, -1])
    func anEnvelopeWithAByteChangedThrowsCannotUnwrap(offset: Int) throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            var envelope = try DataKey().envelope(to: sut.devicePublicKey(), authenticating: Data())
            envelope[offset < 0 ? envelope.count + offset : offset] ^= 1
            let tampered = envelope
            let expected = DataKeyError.cannotUnwrap

            let actual = #expect(throws: DataKeyError.self) { try sut.unwrap(tampered, authenticating: Data()) }

            #expect(actual == expected)
        }
    }

    @Test func anEnvelopeOfAnotherLayoutVersionThrowsCannotUnwrap() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            var envelope = try DataKey().envelope(to: sut.devicePublicKey(), authenticating: Data())
            envelope[0] = 2
            let later = envelope
            let expected = DataKeyError.cannotUnwrap

            let actual = #expect(throws: DataKeyError.self) { try sut.unwrap(later, authenticating: Data()) }

            #expect(actual == expected)
        }
    }

    @Test func anEnvelopeOpenedOnADeviceWithNoKeyThrowsCannotUnwrapAndMakesNone() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            let publicKey = try sut.devicePublicKey()
            let envelope = try DataKey().envelope(to: publicKey, authenticating: Data())
            items["deviceKey"] = nil
            let expected = DataKeyError.cannotUnwrap

            let actual = #expect(throws: DataKeyError.self) { try sut.unwrap(envelope, authenticating: Data()) }

            #expect(actual == expected)
            #expect(items.accounts.isEmpty)
        }
    }

    // The two uses are bound to different HPKE infos, so a key kept in this device's Keychain
    // never passes for one another device sent, nor the other way round.
    @Test func anEnvelopeFromTheKeychainDoesNotOpenAsOneSharedByAnotherDevice() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            _ = try sut.makeDataKey(for: .background)
            let kept = try #require(items["dataKey"])
            let expected = DataKeyError.cannotUnwrap

            let actual = #expect(throws: DataKeyError.self) { try sut.unwrap(kept, authenticating: Data()) }

            #expect(actual == expected)
        }
    }

    @Test func aSharedEnvelopeDoesNotOpenAsAKeyKeptInTheKeychain() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            items["dataKey"] = try DataKey().envelope(to: sut.devicePublicKey(), authenticating: Data())
            let expected = DataKeyError.cannotUnwrap

            let actual = #expect(throws: DataKeyError.self) { try sut.dataKey() }

            #expect(actual == expected)
        }
    }

    @Test(arguments: [Data(), Data(repeating: 1, count: 32), Data(repeating: 1, count: 1_215)])
    func anEnvelopeToSomethingOtherThanAnXWingKeyThrowsCannotSeal(recipient: Data) {
        let expected = SealingError.cannotSeal

        let actual = #expect(throws: SealingError.self) { try DataKey().envelope(to: recipient, authenticating: Data()) }

        #expect(actual == expected)
    }

    @Test func aGateIsOpenUnlessMadeHeldAndOpenOnceOpened() {
        let open = DataKeyCreationGate()
        let held = DataKeyCreationGate(held: true)
        let expected = [false, true, false]

        let beforeOpening = [open.isHeld, held.isHeld]
        held.open()
        let actual = beforeOpening + [held.isHeld]

        #expect(actual == expected)
    }
}
