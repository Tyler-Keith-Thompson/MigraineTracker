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

// The person's devices sharing a data key, each simulated by a test container of its own: the real
// key sharing and the real data key store, over that device's mocked Keychain, which keeps its items
// in a KeychainItems (MigraineTrackerTestSupport) and refuses a second item for an account as the
// Keychain does, and a held creation gate, as the iPhone app registers. Every device reaches one
// mocked iCloud zone, whose records the test keeps in a LockIsolated: `save` adds to them, and
// fails as CloudKit does when there is no zone.
// Each test runs a device's pass with a local `pass(on:)`, and reads a device's keys with a local
// `keys(on:)`, each inside a test container of that device's own.
// The pass's clock is a TestClock no test here advances, so no pass reaches its bound.
@Suite(.timeLimit(.minutes(1)))
struct DataKeySharingTests {
    @Test func theFirstDeviceMakesTheKeyAndPublishesItselfWithAnEnvelopeOfItForItself() async throws {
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
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expectedOutcome = KeySharingOutcome.shared

        // The tests run on the Mac; the iPhone simulator's kind is KeySharingCloudKitTests', the one
        // file it runs (SIMULATOR_TEST_SOURCES).
        #if os(macOS)
            let expectedKind = "Mac"
        #else
            let expectedKind = "iPhone"
        #endif

        let (actualOutcome, key, publicKey) = try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.register { gate }
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            Container.keySharingClock.register { AnyClock(TestClock()) }
            let outcome = try await Container.dataKeySharing().run().execute()
            return (outcome, try Container.dataKeyStore().dataKey(), try Container.dataKeyStore().devicePublicKey())
        }
        let records = try #require(zone.value)
        let device = try #require(records.devices.first)
        let wrappedKey = try #require(records.wrappedKeys.first)

        #expect(actualOutcome == expectedOutcome)
        #expect(records.devices.count == 1)
        #expect(device.publicKey == publicKey)
        #expect(device.isNamedAfterItsKey)
        #expect(device.kind == expectedKind)
        #expect(records.wrappedKeys.count == 1)
        #expect(wrappedKey.device == device.identifier)
        #expect(wrappedKey.keyIdentifier == key.identifier)
        #expect(!gate.isHeld)
        verify(database).createZone().called(.once)
    }

    @Test func aSecondDeviceGetsTheIdenticalKeyOnlyOnceAnotherWrapsItForIt() async throws {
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
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard phoneItems[account] == nil else { throw .duplicateItem }
                phoneItems[account] = data
            }
        let padItems = KeychainItems()
        let pad = MockKeychain()
        given(pad)
            .data(account: .any).willProduce { account in padItems[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard padItems[account] == nil else { throw .duplicateItem }
                padItems[account] = data
            }
        let phoneGate = DataKeyCreationGate(held: true)
        let padGate = DataKeyCreationGate(held: true)
        func pass(on keychain: MockKeychain, gate: DataKeyCreationGate) async throws -> KeySharingOutcome {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                return try await Container.dataKeySharing().run().execute()
            }
        }
        func keys(on keychain: MockKeychain) throws -> [DataKey] {
            try withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.dataKeyStore.useProduction()
                Container.dataKeyCreationGate.useProduction()
                return try Container.dataKeyStore().dataKeys()
            }
        }
        _ = try await pass(on: phone, gate: phoneGate)
        let expectedOutcomes: [KeySharingOutcome] = [.awaitingKey, .shared, .shared]

        let beforeWrapping = try await pass(on: pad, gate: padGate)
        let padHeldBeforeWrapping = padItems["dataKey"]
        let padGateHeldBeforeWrapping = padGate.isHeld
        let phoneWrapping = try await pass(on: phone, gate: phoneGate)
        let afterWrapping = try await pass(on: pad, gate: padGate)
        let actual = try keys(on: pad)
        let expected = try keys(on: phone)

        #expect([beforeWrapping, phoneWrapping, afterWrapping] == expectedOutcomes)
        #expect(padHeldBeforeWrapping == nil)
        #expect(padGateHeldBeforeWrapping)
        #expect(actual == expected)
        #expect(actual.count == 1)
    }

    @Test func aDeviceWithNoKeyMakesNoneWhileAnEnvelopeExistsAndItsStoresCannotMakeOne() async throws {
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
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard phoneItems[account] == nil else { throw .duplicateItem }
                phoneItems[account] = data
            }
        let padItems = KeychainItems()
        let pad = MockKeychain()
        given(pad)
            .data(account: .any).willProduce { account in padItems[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard padItems[account] == nil else { throw .duplicateItem }
                padItems[account] = data
            }
        let padGate = DataKeyCreationGate(held: true)
        try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { phone }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.useProduction()
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            Container.keySharingClock.register { AnyClock(TestClock()) }
            _ = try await Container.dataKeySharing().run().execute()
        }
        let expectedOutcome = KeySharingOutcome.awaitingKey
        let expectedError = DataKeyError.awaitingSharedKey

        let (actualOutcome, actualError) = try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { pad }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.register { padGate }
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            Container.keySharingClock.register { AnyClock(TestClock()) }
            let outcome = try await Container.dataKeySharing().run().execute()
            // A store asking for a key now, as the history would.
            let error = #expect(throws: DataKeyError.self) { try Container.dataKeyStore().makeDataKey(for: .background) }
            return (outcome, error)
        }

        #expect(actualOutcome == expectedOutcome)
        #expect(actualError == expectedError)
        #expect(padGate.isHeld)
        #expect(padItems["dataKey"] == nil)
        #expect(zone.value?.devices.count == 2)
    }

    @Test func twoDevicesThatEachMadeAKeyOfflineEndUpHoldingBothAndAgreeOnTheCurrentOne() async throws {
        let zone = LockIsolated<KeyRecords?>(nil)
        let online = LockIsolated(false)
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce {
                DeferredTask<KeyRecords?> {
                    guard online.value else { throw KeySharingError.networkFailure }
                    return zone.value
                }.eraseToAnyUnitOfWork()
            }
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
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard phoneItems[account] == nil else { throw .duplicateItem }
                phoneItems[account] = data
            }
        let padItems = KeychainItems()
        let pad = MockKeychain()
        given(pad)
            .data(account: .any).willProduce { account in padItems[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard padItems[account] == nil else { throw .duplicateItem }
                padItems[account] = data
            }
        let phoneGate = DataKeyCreationGate(held: true)
        let padGate = DataKeyCreationGate(held: true)
        // Offline, a pass fails and opens the gate, and the store makes the key, as the history does
        // on its first save.
        func passOffline(on keychain: MockKeychain, gate: DataKeyCreationGate) async throws -> DataKey {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                _ = try? await Container.dataKeySharing().run().execute()
                return try Container.dataKeyStore().makeDataKey(for: .background)
            }
        }
        func pass(on keychain: MockKeychain, gate: DataKeyCreationGate) async throws -> KeySharingOutcome {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                return try await Container.dataKeySharing().run().execute()
            }
        }
        func current(on keychain: MockKeychain) throws -> (all: [DataKey], current: DataKey) {
            try withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.dataKeyStore.useProduction()
                Container.dataKeyCreationGate.useProduction()
                return (try Container.dataKeyStore().dataKeys(), try Container.dataKeyStore().dataKey())
            }
        }
        let phoneKey = try await passOffline(on: phone, gate: phoneGate)
        let padKey = try await passOffline(on: pad, gate: padGate)
        online.setValue(true)
        let expectedKeys = [phoneKey, padKey].sorted { $0.identifier.lexicographicallyPrecedes($1.identifier) }

        _ = try await pass(on: phone, gate: phoneGate)
        _ = try await pass(on: pad, gate: padGate)
        _ = try await pass(on: phone, gate: phoneGate)
        _ = try await pass(on: pad, gate: padGate)
        let onPhone = try current(on: phone)
        let onPad = try current(on: pad)

        #expect(onPhone.all == expectedKeys)
        #expect(onPad.all == expectedKeys)
        #expect(onPhone.current == expectedKeys.first)
        #expect(onPad.current == expectedKeys.first)
    }

    // A new device finds the person's other device's key and waits for it to be wrapped, yet the
    // person logs a migraine meanwhile: the log makes this device's own key, held gate or not, while
    // a reading kept then still makes none. Once each has run its pass again the two hold both keys
    // and agree on the current one, as two devices that each made a key offline do.
    @Test func aKeyMadeForALoggedMigraineWhileAnotherDevicesKeyIsAwaitedJoinsItsKeyring() async throws {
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
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard phoneItems[account] == nil else { throw .duplicateItem }
                phoneItems[account] = data
            }
        let padItems = KeychainItems()
        let pad = MockKeychain()
        given(pad)
            .data(account: .any).willProduce { account in padItems[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard padItems[account] == nil else { throw .duplicateItem }
                padItems[account] = data
            }
        let phoneGate = DataKeyCreationGate(held: true)
        let padGate = DataKeyCreationGate(held: true)
        func pass(on keychain: MockKeychain, gate: DataKeyCreationGate) async throws -> KeySharingOutcome {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                return try await Container.dataKeySharing().run().execute()
            }
        }
        // A reading kept, then a migraine logged, as the history and the log ask for a key.
        func makeKeys(on keychain: MockKeychain, gate: DataKeyCreationGate) throws -> (reading: DataKeyError?, migraine: DataKey) {
            try withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                let reading = #expect(throws: DataKeyError.self) { try Container.dataKeyStore().makeDataKey(for: .background) }
                return (reading, try Container.dataKeyStore().makeDataKey(for: .personLogged))
            }
        }
        func current(on keychain: MockKeychain) throws -> (all: [DataKey], current: DataKey) {
            try withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.dataKeyStore.useProduction()
                Container.dataKeyCreationGate.useProduction()
                return (try Container.dataKeyStore().dataKeys(), try Container.dataKeyStore().dataKey())
            }
        }
        _ = try await pass(on: phone, gate: phoneGate)
        let phoneKey = try current(on: phone).current
        let awaiting = try await pass(on: pad, gate: padGate)
        let expectedAwaiting = KeySharingOutcome.awaitingKey
        let expectedReadingError = DataKeyError.awaitingSharedKey

        let made = try makeKeys(on: pad, gate: padGate)
        let padGateHeldAfterLogging = padGate.isHeld
        _ = try await pass(on: pad, gate: padGate)
        _ = try await pass(on: phone, gate: phoneGate)
        _ = try await pass(on: pad, gate: padGate)
        let onPhone = try current(on: phone)
        let onPad = try current(on: pad)
        let expectedKeys = [phoneKey, made.migraine].sorted { $0.identifier.lexicographicallyPrecedes($1.identifier) }

        #expect(awaiting == expectedAwaiting)
        #expect(made.reading == expectedReadingError)
        #expect(padGateHeldAfterLogging)
        #expect(made.migraine != phoneKey)
        #expect(onPhone.all == expectedKeys)
        #expect(onPad.all == expectedKeys)
        #expect(onPhone.current == expectedKeys.first)
        #expect(onPad.current == expectedKeys.first)
    }

    @Test func aPassWithNothingNewSavesNothing() async throws {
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
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expected = KeySharingOutcome.shared

        let actual = try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.register { gate }
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            Container.keySharingClock.register { AnyClock(TestClock()) }
            _ = try await Container.dataKeySharing().run().execute()
            return try await Container.dataKeySharing().run().execute()
        }

        #expect(actual == expected)
        verify(database).save(.any).called(.once)
        verify(database).createZone().called(.once)
    }

    @Test func aZoneWithADeviceButNoKeyLetsTheNextDeviceMakeTheFirst() async throws {
        let stranger = DeviceRecord(publicKey: Data(repeating: 0xFF, count: 1_216), kind: .iPad, firstSeen: Date(timeIntervalSince1970: 0))
        let zone = LockIsolated<KeyRecords?>(KeyRecords(devices: [stranger], wrappedKeys: []))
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
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expectedOutcome = KeySharingOutcome.shared

        let (actualOutcome, key) = try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.register { gate }
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            Container.keySharingClock.register { AnyClock(TestClock()) }
            let outcome = try await Container.dataKeySharing().run().execute()
            return (outcome, try Container.dataKeyStore().dataKey())
        }
        let wrappedKeys = zone.value?.wrappedKeys ?? []

        #expect(actualOutcome == expectedOutcome)
        #expect(!gate.isHeld)
        #expect(wrappedKeys.map(\.keyIdentifier) == [key.identifier])
        verify(database).createZone().called(.never)
    }

    // The stranger's key isn't one: 0xFF coefficients are past ML-KEM's modulus. This device's own
    // envelope is the only one.
    @Test func aDeviceWhoseKeyIsNotAnXWingKeyGetsNoEnvelope() async throws {
        let device = DeviceRecord(publicKey: Data(repeating: 0xFF, count: 1_216), kind: .iPad, firstSeen: Date(timeIntervalSince1970: 0))
        let zone = LockIsolated<KeyRecords?>(KeyRecords(devices: [device], wrappedKeys: []))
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
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }

        let publicKey = try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.useProduction()
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            Container.keySharingClock.register { AnyClock(TestClock()) }
            _ = try await Container.dataKeySharing().run().execute()
            return try Container.dataKeyStore().devicePublicKey()
        }
        let expected = [DeviceRecord.identifier(of: publicKey)]
        let actual = zone.value?.wrappedKeys.map(\.device)

        #expect(actual == expected)
    }

    // The impostor's key is an X-Wing key, but its record is named after another: an envelope for
    // it would be bound to a name whose device can't open it. This device's own envelope is the
    // only one.
    @Test func aDeviceRecordNamedAfterAnotherKeyGetsNoEnvelope() async throws {
        let device = DeviceRecord(
            identifier: DeviceRecord.identifier(of: Data([1])),
            publicKey: try XWingMLKEM768X25519.PrivateKey.generate().publicKey.rawRepresentation,
            kind: "iPad",
            firstSeen: Date(timeIntervalSince1970: 0)
        )
        let zone = LockIsolated<KeyRecords?>(KeyRecords(devices: [device], wrappedKeys: []))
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
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }

        let publicKey = try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.useProduction()
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            Container.keySharingClock.register { AnyClock(TestClock()) }
            _ = try await Container.dataKeySharing().run().execute()
            return try Container.dataKeyStore().devicePublicKey()
        }
        let expected = [DeviceRecord.identifier(of: publicKey)]
        let actual = zone.value?.wrappedKeys.map(\.device)

        #expect(actual == expected)
    }

    @Test func noICloudAccountKeepsTheDevicesOwnKeyAloneAndReachesNoFurther() async throws {
        let database = MockKeySharingDatabase()
        given(database).accountIsAvailable().willProduce { DeferredTask<Bool> { false }.eraseToAnyUnitOfWork() }
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expectedOutcome = KeySharingOutcome.localOnly

        let (actualOutcome, made, read) = try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.register { gate }
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            Container.keySharingClock.register { AnyClock(TestClock()) }
            let outcome = try await Container.dataKeySharing().run().execute()
            // The history's first save makes the key, as it did before key sharing.
            let made = try Container.dataKeyStore().makeDataKey(for: .background)
            return (outcome, made, try Container.dataKeyStore().dataKey())
        }

        #expect(actualOutcome == expectedOutcome)
        #expect(!gate.isHeld)
        #expect(read == made)
        verify(database).records().called(.never)
        verify(database).createZone().called(.never)
        verify(database).save(.any).called(.never)
    }
}
