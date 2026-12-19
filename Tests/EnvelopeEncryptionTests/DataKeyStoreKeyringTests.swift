import CryptoKit
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineTrackerTestSupport
import Mockable
import Testing

// The data key store holding several keys, as a device does once another of the person's devices
// shared one with it: real, wrapping by HPKE with X-Wing through CryptoKit, over a mocked Keychain
// that keeps its items in a KeychainItems (MigraineTrackerTestSupport).
@Suite
struct DataKeyStoreKeyringTests {
    @Test func aKeptKeyIsHeldBesideTheMadeOneAndTheOneWithTheFirstIdentifierIsCurrent() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                    guard items[account] == nil else { throw .duplicateItem }
                    items[account] = data
                }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            let made = try sut.makeDataKey(for: .background)
            let received = DataKey()
            let expectedKeys = [made, received].sorted { $0.identifier.lexicographicallyPrecedes($1.identifier) }
            let expectedAccounts = ["dataKey", "dataKey.1", "deviceKey"]

            try sut.keep(received)
            let actualKeys = try sut.dataKeys()
            let actualCurrent = try sut.dataKey()
            let actualAccounts = items.accounts

            #expect(actualKeys == expectedKeys)
            #expect(actualCurrent == expectedKeys.first)
            #expect(actualAccounts == expectedAccounts)
        }
    }

    @Test func eachHeldKeyIsFoundByItsIdentifier() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                    guard items[account] == nil else { throw .duplicateItem }
                    items[account] = data
                }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            let made = try sut.makeDataKey(for: .background)
            let first = DataKey()
            let second = DataKey()
            try sut.keep(first)
            try sut.keep(second)
            let expected = [made, first, second]

            let actual = try expected.map { key throws(DataKeyError) in try sut.dataKey(identifiedBy: key.identifier) }

            #expect(actual == expected)
        }
    }

    @Test func aKeyNotHeldThrowsMissingByItsIdentifier() throws {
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
            let expected = DataKeyError.missing

            let actual = #expect(throws: DataKeyError.self) { try sut.dataKey(identifiedBy: DataKey().identifier) }

            #expect(actual == expected)
        }
    }

    @Test func noKeyHeldThrowsMissingFromEveryRead() {
        withTestContainer {
            let keychain = MockKeychain()
            given(keychain).data(account: .any).willReturn(nil)
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let expected: [DataKeyError?] = [.missing, .missing]

            let sut = Container.dataKeyStore()
            let fromAll = #expect(throws: DataKeyError.self) { try sut.dataKeys() }
            let fromIdentifier = #expect(throws: DataKeyError.self) { try sut.dataKey(identifiedBy: DataKey().identifier) }
            let actual = [fromAll, fromIdentifier]

            #expect(actual == expected)
        }
    }

    @Test func aKeyKeptOnADeviceWithNoneIsItsFirstAndOnlyKey() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                    guard items[account] == nil else { throw .duplicateItem }
                    items[account] = data
                }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            let expected = DataKey()
            let expectedError = DataKeyError.alreadyExists

            try sut.keep(expected)
            let actual = try sut.dataKey()
            let actualError = #expect(throws: DataKeyError.self) { try sut.makeDataKey(for: .background) }

            #expect(actual == expected)
            #expect(actualError == expectedError)
            #expect(items.accounts == ["dataKey", "deviceKey"])
        }
    }

    @Test func keepingAKeyHeldAlreadyKeepsNothingMore() throws {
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
            let made = try sut.makeDataKey(for: .background)
            let expected = [made]

            try sut.keep(made)
            let actual = try sut.dataKeys()

            #expect(actual == expected)
            verify(keychain).add(.any, account: .value("dataKey.1")).called(.never)
        }
    }

    @Test func aSlotFilledWithTheSameKeyBetweenTheReadAndTheAddKeepsNothingMore() throws {
        try withTestContainer {
            // The store's own envelopes, kept through a first Keychain: the made key's, then the
            // arriving one's in the second slot.
            let items = KeychainItems()
            let first = MockKeychain()
            given(first)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { first }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let arriving = DataKey()
            _ = try Container.dataKeyStore().makeDataKey(for: .background)
            try Container.dataKeyStore().keep(arriving)
            let seed = try #require(items["deviceKey"])
            let held = try #require(items["dataKey"])
            let filled = try #require(items["dataKey.1"])
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .value("deviceKey")).willReturn(seed)
                .data(account: .value("dataKey")).willReturn(held)
                // Empty when first read, then holding the key another call kept meanwhile.
                .data(account: .value("dataKey.1")).willReturn(nil)
                .data(account: .value("dataKey.1")).willReturn(filled)
                .add(.any, account: .value("dataKey.1")).willThrow(KeychainError.duplicateItem)
            Container.envelopeEncryptionKeychain.register { keychain }
            let sut = Container.dataKeyStore()

            try sut.keep(arriving)

            verify(keychain).add(.any, account: .value("dataKey.2")).called(.never)
        }
    }

    @Test func aSlotFilledWithAnotherKeyBetweenTheReadAndTheAddKeepsTheKeyInTheNext() throws {
        try withTestContainer {
            // The store's own envelopes, kept through a first Keychain: the made key's, then
            // another's in the second slot.
            let items = KeychainItems()
            let first = MockKeychain()
            given(first)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { first }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            _ = try Container.dataKeyStore().makeDataKey(for: .background)
            try Container.dataKeyStore().keep(DataKey())
            let seed = try #require(items["deviceKey"])
            let held = try #require(items["dataKey"])
            let filled = try #require(items["dataKey.1"])
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .value("deviceKey")).willReturn(seed)
                .data(account: .value("dataKey")).willReturn(held)
                .data(account: .value("dataKey.1")).willReturn(nil)
                .data(account: .value("dataKey.1")).willReturn(filled)
                .data(account: .value("dataKey.2")).willReturn(nil)
                .add(.any, account: .value("dataKey.1")).willThrow(KeychainError.duplicateItem)
                .add(.any, account: .value("dataKey.2")).willReturn()
            Container.envelopeEncryptionKeychain.register { keychain }
            let sut = Container.dataKeyStore()

            try sut.keep(DataKey())

            verify(keychain).add(.any, account: .value("dataKey.2")).called(.once)
        }
    }

    @Test func aKeychainWithNoRoomLeftThrowsFailureFromKeeping() throws {
        try withTestContainer {
            let seed = try XWingMLKEM768X25519.PrivateKey.generate().seedRepresentation
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .value("deviceKey")).willReturn(seed)
                // Every slot reads empty, and every add finds one there.
                .data(account: .any).willReturn(nil)
                .add(.any, account: .any).willThrow(KeychainError.duplicateItem)
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let sut = Container.dataKeyStore()
            let expected = DataKeyError.failure

            let actual = #expect(throws: DataKeyError.self) { try sut.keep(DataKey()) }

            #expect(actual == expected)
        }
    }

    @Test func aKeptKeyThatDoesNotOpenThrowsCannotUnwrapFromEveryRead() throws {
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
            try sut.keep(DataKey())
            // The second slot's envelope with its last byte changed.
            var envelope = try #require(items["dataKey.1"])
            envelope[envelope.count - 1] ^= 1
            items["dataKey.1"] = envelope
            let expected: [DataKeyError?] = [.cannotUnwrap, .cannotUnwrap, .cannotUnwrap]

            let fromCurrent = #expect(throws: DataKeyError.self) { try sut.dataKey() }
            let fromAll = #expect(throws: DataKeyError.self) { try sut.dataKeys() }
            let fromKeeping = #expect(throws: DataKeyError.self) { try sut.keep(DataKey()) }
            let actual = [fromCurrent, fromAll, fromKeeping]

            #expect(actual == expected)
        }
    }

    // As an earlier version kept its one key: HPKE with no authenticated data, under the info that
    // names the layout's version. The key's bytes are known, so its identifier is too.
    @Test func aKeyKeptByAnEarlierVersionIsTheCurrentOne() throws {
        try withTestContainer {
            let deviceKey = try XWingMLKEM768X25519.PrivateKey.generate()
            let bytes = Data(repeating: 9, count: 32)
            var sender = try HPKE.Sender(
                recipientKey: deviceKey.publicKey,
                ciphersuite: .XWingMLKEM768X25519_SHA256_AES_GCM_256,
                info: Data("EnvelopeEncryption data key".utf8) + Data([1])
            )
            let ciphertext = try sender.seal(bytes)
            let items = KeychainItems()
            items["deviceKey"] = deviceKey.seedRepresentation
            items["dataKey"] = Data([1]) + sender.encapsulatedKey + ciphertext
            let keychain = MockKeychain()
            given(keychain).data(account: .any).willProduce { account in items[account] }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let label = Data("EnvelopeEncryption data key identifier".utf8)
            let expected = Data(HMAC<SHA256>.authenticationCode(for: label, using: SymmetricKey(data: bytes)).prefix(16))

            let sut = Container.dataKeyStore()
            let actual = try sut.dataKey().identifier

            #expect(actual == expected)
        }
    }

    @Test func aHeldGateRefusesToMakeAKeyAndKeepsNothing() {
        withTestContainer {
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willReturn(nil)
                .add(.any, account: .any).willReturn()
            Container.envelopeEncryptionKeychain.register { keychain }
            let gate = DataKeyCreationGate(held: true)
            Container.dataKeyCreationGate.register { gate }
            Container.dataKeyStore.useProduction()
            let expected = DataKeyError.awaitingSharedKey

            let sut = Container.dataKeyStore()
            let actual = #expect(throws: DataKeyError.self) { try sut.makeDataKey(for: .background) }

            #expect(actual == expected)
            verify(keychain).add(.any, account: .any).called(.never)
        }
    }

    @Test func aHeldGateStillMakesAKeyForAnEntryThePersonLogsAndStaysHeld() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            let gate = DataKeyCreationGate(held: true)
            Container.dataKeyCreationGate.register { gate }
            Container.dataKeyStore.useProduction()
            let sut = Container.dataKeyStore()

            let expected = try sut.makeDataKey(for: .personLogged)
            let actual = try sut.dataKey()

            #expect(actual == expected)
            #expect(gate.isHeld)
        }
    }

    @Test func aHeldGateAdmitsOnlyAnEntryThePersonLogsAndAnOpenOneAdmitsBoth() {
        let held = DataKeyCreationGate(held: true)
        let open = DataKeyCreationGate()
        let expected = [true, false, true, true]

        let actual = [
            held.admits(.personLogged),
            held.admits(.background),
            open.admits(.personLogged),
            open.admits(.background)
        ]

        #expect(actual == expected)
    }

    @Test func aGateOpenedAfterBeingHeldLetsAKeyBeMade() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            let gate = DataKeyCreationGate(held: true)
            Container.dataKeyCreationGate.register { gate }
            Container.dataKeyStore.useProduction()
            let sut = Container.dataKeyStore()

            gate.open()
            let expected = try sut.makeDataKey(for: .background)
            let actual = try sut.dataKey()

            #expect(actual == expected)
        }
    }
}
