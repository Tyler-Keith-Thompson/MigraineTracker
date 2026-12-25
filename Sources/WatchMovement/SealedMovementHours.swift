import EnvelopeEncryption
import Foundation
import os

// An actor, as the sharing record is: every call reads and writes the one list and the one file in
// turn, off the caller's thread, and the hops cost nothing beside a Keychain read or a write. The
// file is read and opened once and kept, each hour beside its sealed bytes, so a later call neither
// reads the file nor opens an hour again, and a write seals only what is new.
/// The store's hours, read on first use, and written back whole after each change and once some have
/// passed their 400 days; what can't be sealed or written yet waits in memory for the next call.
actor SealedMovementHours {
    private static let logger = Logger(subsystem: "WatchMovement", category: "SealedMovementHours")

    // Past the year the model learns from, so the first hours of that year keep the two days before them
    // their movement is read from.
    /// How long after its start an hour is kept: 400 days.
    static let retention: TimeInterval = 400 * 24 * 60 * 60

    private let storage: MovementHourStorage
    private let keys: any MovementHourKeys
    /// The hours kept, each with its sealed bytes, by their starts, or nil until read.
    private var kept: [Date: Kept]?
    /// The hours given but not yet sealed and written, by their starts.
    private var pending: [Date: ReceivedMovementHour] = [:]

    /// The hours kept in `storage`, sealed under the keys `keys` gives; nothing is read until the
    /// first call.
    init(_ storage: MovementHourStorage, keys: any MovementHourKeys) {
        self.storage = storage
        self.keys = keys
    }

    /// Keeps `hours`, then writes everything the store keeps at `now`.
    ///
    /// The hours are remembered before anything can fail: what can't be written yet waits in memory,
    /// is read back with the rest, and is written by the next call that can.
    func keep(_ hours: [ReceivedMovementHour], now: Date) throws(MovementHourStoreError) {
        for hour in hours where Self.isKept(hour, at: now) && hour.recordsMore(than: pending[hour.hour.start]) {
            pending[hour.hour.start] = hour
        }
        var updated = try loaded()
        let new = pending.values.filter { $0.recordsMore(than: updated[$0.hour.start]?.received) }
        // Nothing to add writes nothing, so it makes no key and no file.
        guard !new.isEmpty else {
            pending = [:]
            return
        }
        let key = try keys.sealingKey()
        for hour in new {
            updated[hour.hour.start] = Kept(received: hour, sealed: try SealedMovementHour(hour, sealedWith: key))
        }
        updated = updated.filter { Self.isKept($0.value.received, at: now) }
        try write(updated)
        kept = updated
        pending = [:]
    }

    // A read prunes too, as the watch may never send another hour, and with it a keep that would. A
    // write that fails is logged by the storage and tried again by the next read: this one still
    // gives what it read, and nothing expired.
    /// The hours kept at `now` that start in `interval`, its end left out, earliest first, those
    /// waiting to be written included; the expired ones are dropped from the storage.
    func hours(in interval: DateInterval, now: Date) throws(MovementHourStoreError) -> [ReceivedMovementHour] {
        let everything = try loaded()
        let current = everything.filter { Self.isKept($0.value.received, at: now) }
        if current.count < everything.count, (try? write(current)) != nil {
            kept = current
        }
        pending = pending.filter { Self.isKept($0.value, at: now) }
        return current.mapValues(\.received).merging(pending) { written, waiting in waiting.recordsMore(than: written) ? waiting : written }
            .values
            .filter { $0.hour.start >= interval.start && $0.hour.start < interval.end }
            .sorted { $0.hour.start < $1.hour.start }
    }

    /// Writes `hours` in place of every hour in the storage, earliest first.
    private func write(_ hours: [Date: Kept]) throws(MovementHourStoreError) {
        try storage.write(hours.values.sorted { $0.received.hour.start < $1.received.hour.start }.map(\.sealed))
    }

    private static func isKept(_ hour: ReceivedMovementHour, at now: Date) -> Bool {
        now.timeIntervalSince(hour.hour.start) <= retention
    }

    // Opened at once, so a key that can't be read for now (a locked Keychain) fails the call rather
    // than losing hours; an hour under a key no longer held, or that doesn't open, is passed over
    // and goes with the next write.
    /// The hours kept, read from the storage the first time.
    private func loaded() throws(MovementHourStoreError) -> [Date: Kept] {
        if let kept { return kept }
        var opened: [Date: Kept] = [:]
        var keysByIdentifier: [Data: DataKey] = [:]
        var passedOver = false
        for sealed in try storage.read() {
            let key: DataKey?
            if let held = keysByIdentifier[sealed.keyIdentifier] {
                key = held
            } else {
                key = try keys.key(identifiedBy: sealed.keyIdentifier)
                keysByIdentifier[sealed.keyIdentifier] = key
            }
            guard let key, let hour = sealed.opened(with: key) else {
                passedOver = true
                continue
            }
            opened[hour.hour.start] = Kept(received: hour, sealed: sealed)
        }
        if passedOver {
            // Without how many: that would say how long the person has worn the watch.
            Self.logger.notice("Passed over records that didn't open")
        }
        kept = opened
        return opened
    }

    /// An hour kept, with the sealed bytes it is written as.
    private struct Kept: Sendable {
        let received: ReceivedMovementHour
        let sealed: SealedMovementHour
    }
}

extension ReceivedMovementHour {
    /// Whether this hour stands over `other`, another reading of the same hour: it recorded more
    /// seconds, or there is no other. When each arrived decides nothing.
    fileprivate func recordsMore(than other: ReceivedMovementHour?) -> Bool {
        guard let other else { return true }
        return hour.recordedSeconds > other.hour.recordedSeconds
    }
}
