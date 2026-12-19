import Afluent
import Clocks
import ConcurrencyExtras
import CryptoKit
import DependencyInjection
import EnvelopeEncryption
import Foundation
import KeySharing
import MigraineTrackerTestSupport
import Mockable
import Testing

// What a caller of key sharing sees when iCloud or the Keychain fails, set up as DataKeySharingTests
// sets up a device: the real key sharing and data key store over a mocked Keychain that keeps its
// items in a KeychainItems, a held creation gate, and a mocked iCloud zone.
// The pass's clock is a TestClock no test here advances, so no pass reaches its bound.
@Suite(.timeLimit(.minutes(1)))
struct KeySharingFailureTests {
    static let cloudFailures: [KeySharingError] = [.networkFailure, .quotaExceeded, .notAuthenticated, .zoneMissing, .failure]

    @Test(arguments: cloudFailures)
    func anAccountThatCanNotBeAskedAboutThrowsWhatItMeansAndOpensTheGate(error: KeySharingError) async {
        let database = MockKeySharingDatabase()
        given(database).accountIsAvailable().willProduce { DeferredTask<Bool> { throw error }.eraseToAnyUnitOfWork() }
        let keychain = MockKeychain()
        given(keychain).data(account: .any).willReturn(nil)
        let gate = DataKeyCreationGate(held: true)
        let expected = error

        let actual = await #expect(throws: KeySharingError.self) {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                _ = try await Container.dataKeySharing().run().execute()
            }
        }

        #expect(actual == expected)
        #expect(!gate.isHeld)
        verify(database).records().called(.never)
    }

    // Offline at the first launch: the device can't learn of another's key, so it opens the gate and
    // its stores make a key of their own, which joins the others' once the devices share.
    @Test(arguments: cloudFailures)
    func aZoneThatCanNotBeReadThrowsWhatItMeansOpensTheGateAndMakesNoKeyItself(error: KeySharingError) async {
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce { DeferredTask<KeyRecords?> { throw error }.eraseToAnyUnitOfWork() }
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account in items[account] = data }
        let gate = DataKeyCreationGate(held: true)
        let expected = error

        let actual = await #expect(throws: KeySharingError.self) {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                _ = try await Container.dataKeySharing().run().execute()
            }
        }

        #expect(actual == expected)
        #expect(!gate.isHeld)
        #expect(items["dataKey"] == nil)
        verify(database).save(.any).called(.never)
    }

    @Test(arguments: cloudFailures)
    func aZoneThatCanNotBeMadeThrowsWhatItMeansAndTheMadeKeyStays(error: KeySharingError) async {
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce { DeferredTask<KeyRecords?> { nil }.eraseToAnyUnitOfWork() }
            .createZone().willProduce { DeferredTask<Void> { throw error }.eraseToAnyUnitOfWork() }
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account in items[account] = data }
        let gate = DataKeyCreationGate(held: true)
        let expected = error

        let actual = await #expect(throws: KeySharingError.self) {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                _ = try await Container.dataKeySharing().run().execute()
            }
        }

        #expect(actual == expected)
        #expect(!gate.isHeld)
        #expect(items["dataKey"] != nil)
        verify(database).save(.any).called(.never)
    }

    @Test(arguments: cloudFailures)
    func recordsThatCanNotBeSavedThrowWhatTheyMeanAndTheNextPassPublishesThem(error: KeySharingError) async throws {
        let zone = LockIsolated<KeyRecords?>(nil)
        let failing = LockIsolated(true)
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce { DeferredTask<KeyRecords?> { zone.value }.eraseToAnyUnitOfWork() }
            .createZone().willProduce {
                DeferredTask<Void> { zone.withValue { $0 = $0 ?? KeyRecords(devices: [], wrappedKeys: []) } }.eraseToAnyUnitOfWork()
            }
            .save(.any).willProduce { records in
                DeferredTask<Void> {
                    guard !failing.value else { throw error }
                    try zone.withValue { current in
                        guard let held = current else { throw KeySharingError.zoneMissing }
                        current = KeyRecords(devices: held.devices + records.devices, wrappedKeys: held.wrappedKeys + records.wrappedKeys)
                    }
                }.eraseToAnyUnitOfWork()
            }
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        func pass() async throws -> KeySharingOutcome {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.useProduction()
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                return try await Container.dataKeySharing().run().execute()
            }
        }
        let expectedError = error
        let expectedOutcome = KeySharingOutcome.shared

        let actualError = await #expect(throws: KeySharingError.self) { try await pass() }
        failing.setValue(false)
        let actualOutcome = try await pass()

        #expect(actualError == expectedError)
        #expect(actualOutcome == expectedOutcome)
        #expect(zone.value?.devices.count == 1)
        #expect(zone.value?.wrappedKeys.count == 1)
    }

    @Test(arguments: cloudFailures)
    func aDeviceAwaitingAKeyThatCanNotPublishItselfThrowsWhatItMeansAndKeepsTheGateHeld(error: KeySharingError) async throws {
        let phone = DeviceRecord(publicKey: Data(repeating: 0xFF, count: 1_216), kind: .iPhone, firstSeen: Date(timeIntervalSince1970: 0))
        let envelope = WrappedKeyRecord(
            device: phone.identifier,
            keyIdentifier: Data(repeating: 1, count: 16),
            envelope: Data(repeating: 1, count: 1_200)
        )
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce { DeferredTask<KeyRecords?> { KeyRecords(devices: [phone], wrappedKeys: [envelope]) }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask<Void> { throw error }.eraseToAnyUnitOfWork() }
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account in items[account] = data }
        let gate = DataKeyCreationGate(held: true)
        let expected = error

        let actual = await #expect(throws: KeySharingError.self) {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                _ = try await Container.dataKeySharing().run().execute()
            }
        }

        #expect(actual == expected)
        #expect(gate.isHeld)
        #expect(items["dataKey"] == nil)
    }

    @Test func anErrorOtherThanKeySharingsFromTheZoneThrowsFailure() async {
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce { DeferredTask<KeyRecords?> { throw CocoaError(.fileReadUnknown) }.eraseToAnyUnitOfWork() }
        let keychain = MockKeychain()
        given(keychain).data(account: .any).willReturn(nil)
        let expected = KeySharingError.failure

        let actual = await #expect(throws: KeySharingError.self) {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.useProduction()
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                _ = try await Container.dataKeySharing().run().execute()
            }
        }

        #expect(actual == expected)
    }

    @Test func aLockedKeychainThrowsDataKeyUnavailableAndOpensTheGate() async {
        let database = MockKeySharingDatabase()
        given(database).accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
        let keychain = MockKeychain()
        given(keychain).data(account: .any).willThrow(KeychainError.interactionNotAllowed)
        let gate = DataKeyCreationGate(held: true)
        let expected = KeySharingError.dataKeyUnavailable

        let actual = await #expect(throws: KeySharingError.self) {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                _ = try await Container.dataKeySharing().run().execute()
            }
        }

        #expect(actual == expected)
        #expect(!gate.isHeld)
        verify(database).records().called(.never)
    }

    @Test func aKeychainThatWontKeepAReceivedKeyThrowsDataKeyUnavailable() async throws {
        let zone = LockIsolated<KeyRecords?>(nil)
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce { DeferredTask<KeyRecords?> { zone.value }.eraseToAnyUnitOfWork() }
            .createZone().willProduce {
                DeferredTask<Void> { zone.withValue { $0 = $0 ?? KeyRecords(devices: [], wrappedKeys: []) } }.eraseToAnyUnitOfWork()
            }
            .save(.any).willProduce { records in
                DeferredTask<Void> {
                    try zone.withValue { current in
                        guard let held = current else { throw KeySharingError.zoneMissing }
                        current = KeyRecords(devices: held.devices + records.devices, wrappedKeys: held.wrappedKeys + records.wrappedKeys)
                    }
                }.eraseToAnyUnitOfWork()
            }
        let phoneItems = KeychainItems()
        let phone = MockKeychain()
        given(phone)
            .data(account: .any).willProduce { account in phoneItems[account] }
            .add(.any, account: .any).willProduce { data, account in phoneItems[account] = data }
        let padItems = KeychainItems()
        // Keeps the device key, and fails to keep any data key.
        let pad = MockKeychain()
        given(pad)
            .data(account: .any).willProduce { account in padItems[account] }
            .add(.any, account: .value("deviceKey")).willProduce { data, account in padItems[account] = data }
            .add(.any, account: .value("dataKey")).willThrow(KeychainError.failure)
        func pass(on keychain: MockKeychain) async throws -> KeySharingOutcome {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.useProduction()
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                return try await Container.dataKeySharing().run().execute()
            }
        }
        _ = try await pass(on: phone)
        _ = try await pass(on: pad)
        _ = try await pass(on: phone)
        let expected = KeySharingError.dataKeyUnavailable

        let actual = await #expect(throws: KeySharingError.self) { try await pass(on: pad) }

        #expect(actual == expected)
    }

    // The pass found no key, then a store made one before the pass could: that key is shared.
    @Test func aKeyAStoreMadeSinceThePassReadTheKeysIsTheOneShared() async throws {
        let key = DataKey()
        let publicKey = try XWingMLKEM768X25519.PrivateKey.generate().publicKey.rawRepresentation
        let saved = LockIsolated<[KeyRecords]>([])
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce { DeferredTask<KeyRecords?> { nil }.eraseToAnyUnitOfWork() }
            .createZone().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { records in DeferredTask<Void> { saved.withValue { $0.append(records) } }.eraseToAnyUnitOfWork() }
        let store = MockDataKeyStore()
        given(store)
            .dataKeys().willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willThrow(DataKeyError.alreadyExists)
            .dataKey().willReturn(key)
            .devicePublicKey().willReturn(publicKey)
        let expected = [key.identifier]

        try await withTestContainer {
            Container.dataKeyStore.register { store }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.useProduction()
            Container.dataKeySharing.useProduction()
            Container.keySharingClock.register { AnyClock(TestClock()) }
            _ = try await Container.dataKeySharing().run().execute()
        }
        let actual = saved.value.flatMap(\.wrappedKeys).map(\.keyIdentifier)

        #expect(actual == expected)
    }

    @Test(arguments: [DataKeyError.locked, .failure, .awaitingSharedKey])
    func aKeyThatCanNotBeMadeThrowsDataKeyUnavailable(error: DataKeyError) async throws {
        let publicKey = try XWingMLKEM768X25519.PrivateKey.generate().publicKey.rawRepresentation
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce { DeferredTask<KeyRecords?> { nil }.eraseToAnyUnitOfWork() }
        let store = MockDataKeyStore()
        given(store)
            .dataKeys().willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willThrow(error)
            .devicePublicKey().willReturn(publicKey)
        let expected = KeySharingError.dataKeyUnavailable

        let actual = await #expect(throws: KeySharingError.self) {
            try await withTestContainer {
                Container.dataKeyStore.register { store }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                _ = try await Container.dataKeySharing().run().execute()
            }
        }

        #expect(actual == expected)
        verify(database).createZone().called(.never)
    }

    @Test func aDevicePublicKeyThatCanNotBeHadThrowsDataKeyUnavailable() async throws {
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce { DeferredTask<KeyRecords?> { nil }.eraseToAnyUnitOfWork() }
        let store = MockDataKeyStore()
        given(store)
            .dataKeys().willReturn([DataKey()])
            .devicePublicKey().willThrow(DataKeyError.locked)
        let expected = KeySharingError.dataKeyUnavailable

        let actual = await #expect(throws: KeySharingError.self) {
            try await withTestContainer {
                Container.dataKeyStore.register { store }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                _ = try await Container.dataKeySharing().run().execute()
            }
        }

        #expect(actual == expected)
    }
}
