import CryptoKit
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineTrackerTestSupport
import Mockable
import Testing

// The data key store, real, wrapping and unwrapping by HPKE with X-Wing through CryptoKit; only the
// Keychain is a mock. Where a test needs the Keychain to keep what it is given, the mock keeps its
// items in a KeychainItems (MigraineTrackerTestSupport), written by `add` and read by
// `data(account:)`.
@Suite
struct DataKeyStoreTests {
    @Test func aMadeDataKeyIsTheOneReadBack() throws {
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
            let expected = try sut.makeDataKey(for: .background)
            let actual = try sut.dataKey()

            #expect(actual == expected)
        }
    }

    @Test func makingADataKeyKeepsTheDeviceKeysSeedAndTheWrappedKeyAndNothingElse() throws {
        try withTestContainer {
            let items = KeychainItems()
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .add(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let expectedAccounts = ["dataKey", "deviceKey"]
            let expectedSeedCount = 32

            let sut = Container.dataKeyStore()
            _ = try sut.makeDataKey(for: .background)
            let actualAccounts = items.accounts
            let actualSeedCount = items["deviceKey"]?.count

            #expect(actualAccounts == expectedAccounts)
            #expect(actualSeedCount == expectedSeedCount)
        }
    }

    @Test func aDataKeyMadeWhenTheDeviceKeyIsKeptAlreadyIsWrappedToThatOne() throws {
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
            let seed = try #require(items["deviceKey"])
            // The wrapped key gone, as if it had never been made; the device key stays.
            items["dataKey"] = nil

            let expected = try sut.makeDataKey(for: .background)
            let actual = try sut.dataKey()

            #expect(actual == expected)
            #expect(items["deviceKey"] == seed)
            verify(keychain).add(.any, account: .value("deviceKey")).called(.once)
        }
    }

    @Test func noDataKeyKeptThrowsMissing() {
        withTestContainer {
            let keychain = MockKeychain()
            given(keychain).data(account: .any).willReturn(nil)
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let expected = DataKeyError.missing

            let sut = Container.dataKeyStore()
            let actual = #expect(throws: DataKeyError.self) { try sut.dataKey() }

            #expect(actual == expected)
        }
    }

    @Test func aWrappedKeyKeptWithoutTheDeviceKeyThrowsCannotUnwrap() throws {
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
            items["deviceKey"] = nil
            let expected = DataKeyError.cannotUnwrap

            let actual = #expect(throws: DataKeyError.self) { try sut.dataKey() }

            #expect(actual == expected)
        }
    }

    @Test func aWrappedKeyOpenedWithAnotherDevicesKeyThrowsCannotUnwrap() throws {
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
            // This device's wrapped key, beside another device's key.
            items["deviceKey"] = try XWingMLKEM768X25519.PrivateKey.generate().seedRepresentation
            let expected = DataKeyError.cannotUnwrap

            let actual = #expect(throws: DataKeyError.self) { try sut.dataKey() }

            #expect(actual == expected)
        }
    }

    @Test func aDeviceKeySeedOfTheWrongLengthThrowsCannotUnwrap() throws {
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
            items["deviceKey"] = Data(repeating: 7, count: 31)
            let expected = DataKeyError.cannotUnwrap

            let fromReading = #expect(throws: DataKeyError.self) { try sut.dataKey() }
            items["dataKey"] = nil
            let fromMaking = #expect(throws: DataKeyError.self) { try sut.makeDataKey(for: .background) }

            #expect(fromReading == expected)
            #expect(fromMaking == expected)
        }
    }

    @Test func aWrappedKeyWithAnyByteChangedThrowsCannotUnwrap() throws {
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
            let envelope: Data = try #require(items["dataKey"])
            let expected: [DataKeyError?] = Array(repeating: .cannotUnwrap, count: envelope.count)

            // Every byte in turn, the encapsulated key's and the ciphertext's among them.
            func unwrapping(withByteChangedAt offset: Int) -> DataKeyError? {
                var tampered = envelope
                tampered[tampered.startIndex + offset] ^= 0x01
                items["dataKey"] = tampered
                do throws(DataKeyError) {
                    _ = try sut.dataKey()
                    return nil
                } catch {
                    return error
                }
            }
            let actual = (0 ..< envelope.count).map(unwrapping(withByteChangedAt:))

            #expect(actual == expected)
        }
    }

    @Test func aWrappedKeyCutShortAnywhereThrowsCannotUnwrap() throws {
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
            let envelope: Data = try #require(items["dataKey"])
            // Empty, the version byte alone, the encapsulated key without a ciphertext, and one byte
            // short of the whole.
            let lengths = [0, 1, 1_120, 1_121, envelope.count - 1]
            let expected: [DataKeyError?] = Array(repeating: .cannotUnwrap, count: lengths.count)

            func unwrapping(cutTo length: Int) -> DataKeyError? {
                items["dataKey"] = envelope.prefix(length)
                do throws(DataKeyError) {
                    _ = try sut.dataKey()
                    return nil
                } catch {
                    return error
                }
            }
            let actual = lengths.map(unwrapping(cutTo:))

            #expect(actual == expected)
        }
    }

    @Test func aWrappedKeyThatIsNotTwoHundredFiftySixBitsThrowsCannotUnwrap() throws {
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
            // A 128-bit key wrapped to this device's key the way the store wraps one: a version
            // byte, the encapsulated key, then the ciphertext, under the info bound to version 1.
            let seed = try #require(items["deviceKey"])
            let deviceKey = try XWingMLKEM768X25519.PrivateKey(seedRepresentation: seed, publicKey: nil)
            var sender = try HPKE.Sender(
                recipientKey: deviceKey.publicKey,
                ciphersuite: .XWingMLKEM768X25519_SHA256_AES_GCM_256,
                info: Data("EnvelopeEncryption data key".utf8) + Data([1])
            )
            let ciphertext = try sender.seal(Data(repeating: 9, count: 16))
            items["dataKey"] = Data([1]) + sender.encapsulatedKey + ciphertext
            let expected = DataKeyError.cannotUnwrap

            let actual = #expect(throws: DataKeyError.self) { try sut.dataKey() }

            #expect(actual == expected)
        }
    }

    @Test func aWrappedKeyOpensOnlyUnderTheInfoBoundToItsVersion() throws {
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
            let seed = try #require(items["deviceKey"])
            let deviceKey = try XWingMLKEM768X25519.PrivateKey(seedRepresentation: seed, publicKey: nil)
            let label = Data("EnvelopeEncryption data key".utf8)
            // A 256-bit key in a version-1 envelope, wrapped under the info for version 1, for
            // version 2, and with no version at all.
            let infos = [label + Data([1]), label + Data([2]), label]
            let expected: [DataKeyError?] = [nil, .cannotUnwrap, .cannotUnwrap]

            func unwrapping(wrappedUnder info: Data) throws -> DataKeyError? {
                var sender = try HPKE.Sender(
                    recipientKey: deviceKey.publicKey,
                    ciphersuite: .XWingMLKEM768X25519_SHA256_AES_GCM_256,
                    info: info
                )
                items["dataKey"] = Data([1]) + sender.encapsulatedKey + (try sender.seal(Data(repeating: 9, count: 32)))
                do throws(DataKeyError) {
                    _ = try sut.dataKey()
                    return nil
                } catch {
                    return error
                }
            }
            let actual = try infos.map(unwrapping(wrappedUnder:))

            #expect(actual == expected)
        }
    }

    @Test func aDataKeyMadeWhenOneIsKeptThrowsAlreadyExistsAndLeavesTheKeptOne() throws {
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
            let expectedKey = try sut.makeDataKey(for: .background)
            let expectedError = DataKeyError.alreadyExists

            let actualError = #expect(throws: DataKeyError.self) { try sut.makeDataKey(for: .background) }
            let actualKey = try sut.dataKey()

            #expect(actualError == expectedError)
            #expect(actualKey == expectedKey)
        }
    }

    @Test func aLockedKeychainThrowsLockedFromReadingAndMaking() {
        withTestContainer {
            let keychain = MockKeychain()
            given(keychain).data(account: .any).willThrow(KeychainError.interactionNotAllowed)
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let expected = DataKeyError.locked

            let sut = Container.dataKeyStore()
            let fromReading = #expect(throws: DataKeyError.self) { try sut.dataKey() }
            let fromMaking = #expect(throws: DataKeyError.self) { try sut.makeDataKey(for: .background) }

            #expect(fromReading == expected)
            #expect(fromMaking == expected)
        }
    }

    @Test func aKeychainThatFailsToReadThrowsFailureFromReadingAndMaking() {
        withTestContainer {
            let keychain = MockKeychain()
            given(keychain).data(account: .any).willThrow(KeychainError.failure)
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let expected = DataKeyError.failure

            let sut = Container.dataKeyStore()
            let fromReading = #expect(throws: DataKeyError.self) { try sut.dataKey() }
            let fromMaking = #expect(throws: DataKeyError.self) { try sut.makeDataKey(for: .background) }

            #expect(fromReading == expected)
            #expect(fromMaking == expected)
        }
    }

    @Test func aDeviceKeyTheKeychainWontTakeThrowsItsErrorAndKeepsNoWrappedKey() {
        withTestContainer {
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willReturn(nil)
                .add(.any, account: .value("deviceKey")).willThrow(KeychainError.failure)
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()
            let expected = DataKeyError.failure

            let sut = Container.dataKeyStore()
            let actual = #expect(throws: DataKeyError.self) { try sut.makeDataKey(for: .background) }

            #expect(actual == expected)
            verify(keychain).add(.any, account: .value("dataKey")).called(.never)
        }
    }

    @Test(arguments: [(KeychainError.interactionNotAllowed, DataKeyError.locked), (.failure, .failure), (.duplicateItem, .alreadyExists)])
    func aWrappedKeyTheKeychainWontTakeThrowsWhatItMeans(_ failure: KeychainError, _ expected: DataKeyError) {
        withTestContainer {
            let keychain = MockKeychain()
            given(keychain)
                .data(account: .any).willReturn(nil)
                .add(.any, account: .value("deviceKey")).willReturn()
                .add(.any, account: .value("dataKey")).willThrow(failure)
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.dataKeyStore.useProduction()
            Container.dataKeyCreationGate.useProduction()

            let sut = Container.dataKeyStore()
            let actual = #expect(throws: DataKeyError.self) { try sut.makeDataKey(for: .background) }

            #expect(actual == expected)
        }
    }
}
