import Afluent
import EnvelopeEncryption
import Foundation
import os

// One pass reads everything the zone holds and writes only what is missing, so passes repeat
// safely, and two devices running theirs at once each add their own part: no record is ever
// written by two devices, save an envelope two devices holding the same key both wrap for a third,
// and either of those opens to the same key.
/// One pass of key sharing: this device publishes itself, takes the keys wrapped for it, and wraps
/// each key it holds for each of the person's devices that lacks it.
struct KeySharingPass: Sendable {
    private static let logger = Logger(subsystem: "KeySharing", category: "KeySharingPass")

    let database: any KeySharingDatabase
    let dataKeyStore: any DataKeyStore
    let creationGate: DataKeyCreationGate

    /// Runs the pass.
    ///
    /// - Returns: Where this device's key stands.
    /// - Throws: ``KeySharingError``; the creation gate is then open unless another device's key
    ///   was found first, or the pass was ``KeySharingError/cancelled`` before the zone answered,
    ///   which leaves it as it was.
    func run() async throws(KeySharingError) -> KeySharingOutcome {
        let held: [DataKey]
        let found: KeyRecords?
        do throws(KeySharingError) {
            guard try await cloud({ try await database.accountIsAvailable().execute() }) else {
                // No iCloud account, or one the app can't use: the device keeps its own key alone.
                creationGate.open()
                return .localOnly
            }
            held = try heldKeys()
            found = try await cloud { try await database.records().execute() }
        } catch .cancelled {
            // Cancelled, the pass learned nothing: the gate stays as it was for the next pass.
            throw .cancelled
        } catch {
            // Without an answer the device can't know of another's key, and it must still log a
            // migraine from its first launch offline: it may make its own key, which joins the
            // others' once the devices share.
            creationGate.open()
            throw error
        }
        let awaitingKey = held.isEmpty && !(found?.wrappedKeys.isEmpty ?? true)
        if !awaitingKey {
            creationGate.open()
        }
        let publicKey: Data
        do {
            publicKey = try dataKeyStore.devicePublicKey()
        } catch {
            throw .dataKeyUnavailable
        }
        let thisDevice = DeviceRecord(publicKey: publicKey, kind: await DeviceKind.current, firstSeen: Date())
        guard let found else {
            // No zone: the first of the person's devices to share.
            let keys = held.isEmpty ? [try makeKey()] : held
            try await cloud { try await database.createZone().execute() }
            try await save(KeyRecords(devices: [thisDevice], wrappedKeys: wrapped(keys, for: [thisDevice], besides: [])))
            return .shared
        }
        return try await share(held, through: found, as: thisDevice)
    }

    /// The rest of the pass, once the zone is known to hold `found`.
    private func share(_ held: [DataKey], through found: KeyRecords, as thisDevice: DeviceRecord) async throws(KeySharingError) -> KeySharingOutcome {
        var keys = held
        var rejected = false
        for wrappedKey in found.wrappedKeys where wrappedKey.device == thisDevice.identifier {
            guard !keys.contains(where: { $0.identifier == wrappedKey.keyIdentifier }) else { continue }
            do throws(KeySharingError) {
                let key = try unwrapped(wrappedKey)
                try keep(key)
                keys.append(key)
            } catch .envelopeRejected {
                // The rest of the pass still runs, so one bad envelope doesn't stop this device
                // sharing its keys; the pass throws once it is done.
                Self.logger.error("An envelope addressed to this device was rejected")
                rejected = true
            }
        }
        if keys.isEmpty, found.wrappedKeys.isEmpty {
            // A zone that holds no key yet, as when a first device made it and failed to save:
            // this device is the first to hold one.
            keys = [try makeKey()]
        }
        let published = found.devices.contains { $0.identifier == thisDevice.identifier }
        let devices = published ? found.devices : found.devices + [thisDevice]
        let missing = wrapped(keys, for: devices, besides: found.wrappedKeys)
        if !published || !missing.isEmpty {
            try await save(KeyRecords(devices: published ? [] : [thisDevice], wrappedKeys: missing))
        }
        if rejected {
            throw .envelopeRejected
        }
        return keys.isEmpty ? .awaitingKey : .shared
    }

    /// Every key this device holds, or none.
    private func heldKeys() throws(KeySharingError) -> [DataKey] {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKeys()
        } catch .missing {
            return []
        } catch {
            throw .dataKeyUnavailable
        }
    }

    /// A new key for this device, the first of the person's.
    private func makeKey() throws(KeySharingError) -> DataKey {
        do throws(DataKeyError) {
            // The gate is open by now: this pass found no key of another device's.
            return try dataKeyStore.makeDataKey(for: .background)
        } catch .alreadyExists {
            // A store made it since the keys were read, as it may once the gate is open.
            do {
                return try dataKeyStore.dataKey()
            } catch {
                throw .dataKeyUnavailable
            }
        } catch {
            throw .dataKeyUnavailable
        }
    }

    /// The key `wrappedKey` holds, opened with this device's key.
    ///
    /// - Throws: ``KeySharingError/envelopeRejected`` when it doesn't open, or holds another key
    ///   than it names.
    private func unwrapped(_ wrappedKey: WrappedKeyRecord) throws(KeySharingError) -> DataKey {
        let key: DataKey
        do throws(DataKeyError) {
            key = try dataKeyStore.unwrap(wrappedKey.envelope, authenticating: wrappedKey.authenticatedData)
        } catch .cannotUnwrap {
            throw .envelopeRejected
        } catch {
            throw .dataKeyUnavailable
        }
        guard key.identifier == wrappedKey.keyIdentifier else { throw .envelopeRejected }
        return key
    }

    /// Keeps `key` among this device's keys.
    private func keep(_ key: DataKey) throws(KeySharingError) {
        do {
            try dataKeyStore.keep(key)
        } catch {
            throw .dataKeyUnavailable
        }
    }

    /// An envelope of each of `keys` for each of `devices`, but those `existing` holds already.
    ///
    /// A device whose record isn't named after its own key, or whose key isn't an X-Wing key, gets
    /// none.
    private func wrapped(_ keys: [DataKey], for devices: [DeviceRecord], besides existing: [WrappedKeyRecord]) -> [WrappedKeyRecord] {
        let held = Set(existing.map { [Data($0.device.utf8), $0.keyIdentifier] })
        var made: [WrappedKeyRecord] = []
        for device in devices {
            guard device.isNamedAfterItsKey else {
                Self.logger.notice("A device record not named after its key was passed over")
                continue
            }
            for key in keys where !held.contains([Data(device.identifier.utf8), key.identifier]) {
                let authenticatedData = WrappedKeyRecord.authenticatedData(device: device.identifier, keyIdentifier: key.identifier)
                guard let envelope = try? key.envelope(to: device.publicKey, authenticating: authenticatedData) else {
                    Self.logger.notice("A device record whose key isn't an X-Wing key was passed over")
                    break
                }
                made.append(WrappedKeyRecord(device: device.identifier, keyIdentifier: key.identifier, envelope: envelope))
            }
        }
        return made
    }

    /// Saves `records`.
    private func save(_ records: KeyRecords) async throws(KeySharingError) {
        try await cloud { try await database.save(records).execute() }
    }

    // A cancelled pass makes no call after its cancellation: executing the seam's work in a
    // cancelled task throws CancellationError before the work starts.
    /// What `call` returns, with anything it throws as a ``KeySharingError``.
    private func cloud<Value>(_ call: () async throws -> Value) async throws(KeySharingError) -> Value {
        do {
            return try await call()
        } catch {
            throw KeySharingError(error)
        }
    }
}
