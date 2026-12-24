import EnvelopeEncryption
import Foundation
import os

// An actor, as the hunches' records are: every call reads and writes the one list and the one file
// in turn, off the caller's thread, and the hops cost nothing beside a Keychain read or a write.
// The file is read and opened once and kept, each item beside its sealed bytes, so a later call
// neither reads the file nor opens an item again, and a write seals only what is new.
/// The store's items, read on first use, and written back whole after each change; what can't be
/// sealed or written yet waits in memory for the next call.
actor SealedSharingRecord {
    private static let logger = Logger(subsystem: "SharingRecord", category: "SealedSharingRecord")

    private let storage: SharingRecordStorage
    private let keys: any SharingRecordKeys
    /// The items kept, each with its sealed bytes, in the order recorded, or nil until read.
    private var kept: [Kept]?
    /// Items recorded but not yet sealed and written, in the order recorded.
    private var pending: [SharedItem] = []

    /// The items kept in `storage`, sealed under the keys `keys` gives; nothing is read until the
    /// first call.
    init(_ storage: SharingRecordStorage, keys: any SharingRecordKeys) {
        self.storage = storage
        self.keys = keys
    }

    /// Records `items`, then writes everything recorded that the record keeps at `now`.
    ///
    /// The items are recorded before anything can fail: what can't be written yet waits in memory,
    /// is read back with the rest, and is written by the next call that can. An item with the
    /// identifier of one recorded before is kept once, as it was first recorded.
    func record(_ items: [SharedItem], now: Date) throws(SharingRecordError) {
        // Nothing to add writes nothing, so it makes no key and no file.
        guard !items.isEmpty else { return }
        pending.append(contentsOf: items)
        try writePending(now: now)
    }

    /// Every item the record keeps at `now`, newest first, those waiting to be written included.
    func items(now: Date) throws(SharingRecordError) -> [SharedItem] {
        let written = try loaded().map(\.item)
        return SharingRecordRetention.kept(written + Self.new(pending, besides: written), now: now)
    }

    /// Forgets every item, those waiting to be written too, and removes the file.
    func removeAll() throws(SharingRecordError) {
        pending = []
        try storage.remove()
        kept = []
    }

    // MARK: Reading and writing

    private func writePending(now: Date) throws(SharingRecordError) {
        var updated = try loaded()
        let key = try keys.sealingKey()
        for item in Self.new(pending, besides: updated.map(\.item)) {
            updated.append(Kept(item: item, sealed: try SealedSharedItem(item, sealedWith: key)))
        }
        let keptItems = Set(SharingRecordRetention.kept(updated.map(\.item), now: now).map(\.id))
        updated = updated.filter { keptItems.contains($0.item.id) }
        try storage.write(updated.map(\.sealed))
        kept = updated
        pending = []
    }

    // Opened at once, so a key that can't be read for now (a locked Keychain) fails the call rather
    // than losing items; an item under a key no longer held, or that doesn't open, is passed over
    // and goes with the next write.
    /// The items kept, read from the storage the first time.
    private func loaded() throws(SharingRecordError) -> [Kept] {
        if let kept { return kept }
        var opened: [Kept] = []
        var keysByIdentifier: [Data: DataKey] = [:]
        var passedOver = 0
        for sealed in try storage.read() {
            let key: DataKey?
            if let held = keysByIdentifier[sealed.keyIdentifier] {
                key = held
            } else {
                key = try keys.key(identifiedBy: sealed.keyIdentifier)
                keysByIdentifier[sealed.keyIdentifier] = key
            }
            guard let key, let item = sealed.opened(with: key) else {
                passedOver += 1
                continue
            }
            opened.append(Kept(item: item, sealed: sealed))
        }
        if passedOver > 0 {
            Self.logger.notice("Passed over \(passedOver, privacy: .public) recorded items that didn't open")
        }
        kept = opened
        return opened
    }

    // A destination that sends an item again records it again, as one PostHog takes again after a
    // relaunch that came before its record let it go; the item's identifier is the record's, so it
    // shows once.
    /// The items of `items` whose identifier is in neither `recorded` nor earlier in `items`.
    private static func new(_ items: [SharedItem], besides recorded: [SharedItem]) -> [SharedItem] {
        var seen = Set(recorded.map(\.id))
        return items.filter { seen.insert($0.id).inserted }
    }

    /// An item kept, with the sealed bytes it is written as.
    private struct Kept: Sendable {
        let item: SharedItem
        let sealed: SealedSharedItem
    }
}
