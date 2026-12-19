import Afluent
import Clocks
import ConcurrencyExtras
import DependencyInjection
import EnvelopeEncryption
import Foundation
import KeySharing
import MigraineTrackerTestSupport
import Mockable
import Testing

// Envelopes addressed to a device that it must refuse, set up as DataKeySharingTests sets up the
// person's devices: the phone makes the key and wraps it for the pad, then the pad's envelope is
// changed in the mocked zone before the pad's pass reads it.
// The pass's clock is a TestClock no test here advances, so no pass reaches its bound.
@Suite(.timeLimit(.minutes(1)))
struct KeySharingRejectionTests {
    /// How the pad's envelope is changed.
    enum Tampering: CaseIterable, Sendable {
        /// A byte of its ciphertext flipped.
        case flippedByte
        /// The layout version raised.
        case laterVersion
        /// The phone's own envelope, copied into the pad's record.
        case copiedFromAnotherDevice
        /// The record names another key than the envelope was sealed for.
        case relabelledAsAnotherKey
        /// Sealed for the pad and bound to the key the record names, but holding another key.
        case holdingAnotherKey
    }

    @Test(arguments: Tampering.allCases)
    func anEnvelopeChangedAfterItWasSealedThrowsEnvelopeRejectedAndNothingIsKeptOrMade(tampering: Tampering) async throws {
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
        _ = try await pass(on: phone, gate: DataKeyCreationGate())
        _ = try await pass(on: pad, gate: padGate)
        _ = try await pass(on: phone, gate: DataKeyCreationGate())
        let devices = try #require(zone.value?.devices)
        let padDevice = try #require(devices.last)
        zone.withValue { current in
            guard let held = current else { return }
            let wrappedKeys = held.wrappedKeys.map { wrappedKey -> WrappedKeyRecord in
                guard wrappedKey.device == padDevice.identifier else { return wrappedKey }
                let phoneEnvelope = held.wrappedKeys.first { $0.device != padDevice.identifier }?.envelope ?? Data()
                var envelope = wrappedKey.envelope
                switch tampering {
                case .flippedByte:
                    envelope[envelope.count - 1] ^= 1
                    return WrappedKeyRecord(device: wrappedKey.device, keyIdentifier: wrappedKey.keyIdentifier, envelope: envelope)
                case .laterVersion:
                    envelope[0] = 2
                    return WrappedKeyRecord(device: wrappedKey.device, keyIdentifier: wrappedKey.keyIdentifier, envelope: envelope)
                case .copiedFromAnotherDevice:
                    return WrappedKeyRecord(device: wrappedKey.device, keyIdentifier: wrappedKey.keyIdentifier, envelope: phoneEnvelope)
                case .relabelledAsAnotherKey:
                    return WrappedKeyRecord(device: wrappedKey.device, keyIdentifier: DataKey().identifier, envelope: envelope)
                case .holdingAnotherKey:
                    let authenticatedData = WrappedKeyRecord.authenticatedData(device: wrappedKey.device, keyIdentifier: wrappedKey.keyIdentifier)
                    let other = (try? DataKey().envelope(to: padDevice.publicKey, authenticating: authenticatedData)) ?? Data()
                    return WrappedKeyRecord(device: wrappedKey.device, keyIdentifier: wrappedKey.keyIdentifier, envelope: other)
                }
            }
            current = KeyRecords(devices: held.devices, wrappedKeys: wrappedKeys)
        }
        let expected = KeySharingError.envelopeRejected

        let actual = await #expect(throws: KeySharingError.self) { try await pass(on: pad, gate: padGate) }

        #expect(actual == expected)
        #expect(padItems["dataKey"] == nil)
        #expect(padGate.isHeld)
    }

    @Test func aRejectedEnvelopeStillLetsTheDeviceShareTheKeysItHolds() async throws {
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
        // The pad's own key, made with the gate open, and published to a zone where the phone
        // shared its key first.
        let padKey = try withTestContainer {
            Container.envelopeEncryptionKeychain.register { pad }
            Container.dataKeyCreationGate.useProduction()
            Container.dataKeyStore.useProduction()
            return try Container.dataKeyStore().makeDataKey(for: .background)
        }
        _ = try await pass(on: phone)
        _ = try await pass(on: pad)
        _ = try await pass(on: phone)
        let padDevice = try #require(zone.value?.devices.last)
        let phoneDevice = try #require(zone.value?.devices.first)
        // The phone's key, wrapped for the pad, changed; and the pad's envelope of its own key for
        // the phone gone, so the pad's next pass makes it again.
        zone.withValue { current in
            guard let held = current else { return }
            let wrappedKeys = held.wrappedKeys.compactMap { wrappedKey -> WrappedKeyRecord? in
                if wrappedKey.device == phoneDevice.identifier, wrappedKey.keyIdentifier == padKey.identifier { return nil }
                guard wrappedKey.device == padDevice.identifier, wrappedKey.keyIdentifier != padKey.identifier else { return wrappedKey }
                var envelope = wrappedKey.envelope
                envelope[envelope.count - 1] ^= 1
                return WrappedKeyRecord(device: wrappedKey.device, keyIdentifier: wrappedKey.keyIdentifier, envelope: envelope)
            }
            current = KeyRecords(devices: held.devices, wrappedKeys: wrappedKeys)
        }
        let expected = KeySharingError.envelopeRejected

        let actual = await #expect(throws: KeySharingError.self) { try await pass(on: pad) }
        let rewrapped = zone.value?.wrappedKeys.contains { $0.device == phoneDevice.identifier && $0.keyIdentifier == padKey.identifier }

        #expect(actual == expected)
        #expect(rewrapped == true)
    }
}
