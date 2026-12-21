import BarometerService
import EnvelopeEncryption
import Foundation
import os
import SwiftData

// What the person's other devices need from the history, and what they send back: records as they
// are kept, sealed, never opened on the way out. Readings and summaries never change once kept, so
// what arrives is merged by name, and the receiving store's compaction then thins and sums up as it
// does its own. A name alone doesn't keep a reading from counting twice, though: a reading compacted
// away here is gone by name, and comes again with a full fetch (the sync turned off and on). So an
// hour is summed up once, from whichever came first: a summary that arrives for an hour that holds
// barometer readings or a summary here already is passed over, and a barometer reading that arrives
// for an hour that holds a summary here already is passed over, as the summary holds it, or would
// count it twice beside it. A reading of the barometer's that reaches an hour only after another
// device summed it up is lost to that hour; hours are summed up past 90 days, so few do. The weather's
// readings are never summed up, so each is kept.
// The iPhone's barometer stands over the iPad's (PressureHistoryEntry+DeviceFamily.swift), so "holds"
// above counts only what stands as high: a record of the iPad's is passed over for any of the hour's
// barometer records here, one of the iPhone's only for the iPhone's, and an iPhone record kept beside
// the iPad's of its hour displaces them at every read and at the next compaction. Barometer readings
// of one minute from both devices are both kept by name, as reads and compaction take the iPhone's.
extension PressureHistoryModelActor {
    private static let syncLogger = Logger(subsystem: "PressureHistory", category: "PressureHistorySync")

    /// Up to `limit` records the person's other devices don't hold, readings first, each named first
    /// when it has no name yet.
    ///
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read, or
    ///   ``PressureHistoryError/cannotSave`` when a name can't be written.
    func unsyncedRecords(limit: Int) throws(PressureHistoryError) -> [PressureHistoryRecord] {
        // A fetch limit of 0 is none at all to SwiftData.
        guard limit > 0 else { return [] }
        var readings = FetchDescriptor<SealedPressureReading>(predicate: #Predicate { !$0.synced })
        readings.fetchLimit = limit
        let unsyncedReadings = try fetch(readings)
        var summaries = FetchDescriptor<SealedHourlyPressure>(predicate: #Predicate { !$0.synced })
        summaries.fetchLimit = limit - unsyncedReadings.count
        let unsyncedSummaries = unsyncedReadings.count < limit ? try fetch(summaries) : []
        var named = false
        for record in unsyncedReadings where record.syncName.isEmpty {
            record.syncName = UUID().uuidString
            named = true
        }
        for record in unsyncedSummaries where record.syncName.isEmpty {
            record.syncName = UUID().uuidString
            named = true
        }
        if named {
            try save()
        }
        return unsyncedReadings.map(\.record) + unsyncedSummaries.map(\.record)
    }

    // By name alone: a reading or summary never changes once kept, so one of the name holds what
    // was sent.
    /// Marks each kept record with the name and kind of one of `records` as held by the person's
    /// other devices.
    ///
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read, or
    ///   ``PressureHistoryError/cannotSave`` when it can't be written.
    func markSynced(_ records: [PressureHistoryRecord]) throws(PressureHistoryError) {
        let readingNames = records.filter { $0.kind == .reading }.map(\.name)
        let summaryNames = records.filter { $0.kind == .hourly }.map(\.name)
        let readings = try fetch(FetchDescriptor<SealedPressureReading>(predicate: #Predicate { readingNames.contains($0.syncName) }))
            .filter { !$0.synced }
        let summaries = try fetch(FetchDescriptor<SealedHourlyPressure>(predicate: #Predicate { summaryNames.contains($0.syncName) }))
            .filter { !$0.synced }
        guard !readings.isEmpty || !summaries.isEmpty else { return }
        readings.forEach { $0.synced = true }
        summaries.forEach { $0.synced = true }
        try save()
    }

    /// Keeps each of `records`, sent by another of the person's devices, that this device doesn't
    /// hold by name, and marks each it holds by name as held by the other devices; a summary of an
    /// hour that holds barometer readings or a summary here already, and a barometer reading of an
    /// hour that holds a summary here already, are passed over, unless the record is the iPhone's
    /// and what the hour holds the iPad's alone.
    ///
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read,
    ///   ``PressureHistoryError/wrongDataKey`` when a record is sealed under a key this device
    ///   doesn't hold, or what reading that key throws, or ``PressureHistoryError/cannotSave`` when
    ///   the store can't be written; nothing is kept then.
    func receive(_ records: [PressureHistoryRecord]) throws(PressureHistoryError) {
        do throws(PressureHistoryError) {
            try takeIn(records)
        } catch {
            // What was marked or inserted before the throw would otherwise show in later fetches
            // and go out with the next save, so the records would be kept after all.
            modelContext.rollback()
            throw error
        }
        try save()
    }

    /// Inserts each of `records` ``receive(_:)`` keeps, and marks each held here by name, unsaved.
    ///
    /// - Throws: What ``receive(_:)`` throws but ``PressureHistoryError/cannotSave``; the changes
    ///   made before it are left for the caller to roll back.
    private func takeIn(_ records: [PressureHistoryRecord]) throws(PressureHistoryError) {
        // Every key first: a record kept under a key this device doesn't hold would fail every read
        // of its hour, as a store holding another key's history does.
        let keys = try keys(identifiedBy: records.map(\.keyIdentifier))
        let readingNames = records.filter { $0.kind == .reading }.map(\.name)
        let summaryNames = records.filter { $0.kind == .hourly }.map(\.name)
        let heldReadings = try fetch(FetchDescriptor<SealedPressureReading>(predicate: #Predicate { readingNames.contains($0.syncName) }))
        let heldSummaries = try fetch(FetchDescriptor<SealedHourlyPressure>(predicate: #Predicate { summaryNames.contains($0.syncName) }))
        // What arrived came from iCloud, so iCloud holds each record of its name and kind kept
        // here: never sent again, as after the sync is turned off and on. Only those: a record
        // passed over below leaves this device's own records of its hour as they were, as iCloud
        // never named them.
        heldReadings.filter { !$0.synced }.forEach { $0.synced = true }
        heldSummaries.filter { !$0.synced }.forEach { $0.synced = true }
        var held = Set(heldReadings.map(\.syncName))
        held.formUnion(heldSummaries.map(\.syncName))
        let readingHours = Array(Set(records.filter { $0.kind == .reading }.map(\.hour)))
        var summedUp = summedUpFamilies(
            of: try fetch(FetchDescriptor<SealedHourlyPressure>(predicate: #Predicate { readingHours.contains($0.hour) }))
        )
        for record in records where !held.contains(record.name) {
            held.insert(record.name)
            switch record.kind {
            case .reading:
                if let family = Self.barometerFamily(of: record, keys: keys), summedUp[record.hour, default: []].standsOver(family) {
                    Self.syncLogger.debug("A reading of an hour summed up here already was passed over")
                    continue
                }
                modelContext.insert(SealedPressureReading(record))
            case .hourly:
                let family = Self.summaryFamily(of: record, keys: keys)
                // A summary inserted earlier in the batch counts, as the fetch sees what is pending.
                guard try !barometerFamilies(in: record.hour).standsOver(family) else {
                    Self.syncLogger.debug("A summary of an hour held here already was passed over")
                    continue
                }
                modelContext.insert(SealedHourlyPressure(record))
                summedUp[record.hour, default: []].insert(family)
            }
        }
    }

    /// Marks every record as one the person's other devices don't hold, so each goes out again, as
    /// to an iCloud account that never held them.
    ///
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read, or
    ///   ``PressureHistoryError/cannotSave`` when it can't be written.
    func markAllUnsynced() throws(PressureHistoryError) {
        let readings = try fetch(FetchDescriptor<SealedPressureReading>(predicate: #Predicate { $0.synced }))
        let summaries = try fetch(FetchDescriptor<SealedHourlyPressure>(predicate: #Predicate { $0.synced }))
        guard !readings.isEmpty || !summaries.isEmpty else { return }
        readings.forEach { $0.synced = false }
        summaries.forEach { $0.synced = false }
        try save()
    }

    /// The device family of the barometer reading `record` holds, or nil when it holds another
    /// source's or doesn't open.
    private static func barometerFamily(of record: PressureHistoryRecord, keys: [Data: DataKey]) -> DeviceFamily? {
        // A reading that doesn't open is kept as it came, as any other reading that arrives: reads
        // skip it, as they skip one damaged here.
        guard let key = keys[record.keyIdentifier], let reading = try? SealedPressureReading.reading(in: record, openedWith: key) else {
            return nil
        }
        return reading.deviceFamily
    }

    // One that doesn't open counts as the iPad's, the lowest, so it is passed over for any of the
    // hour's barometer records here, as every summary was before families.
    /// The device family of the summary `record` holds, the iPad's when it doesn't open.
    private static func summaryFamily(of record: PressureHistoryRecord, keys: [Data: DataKey]) -> DeviceFamily {
        guard let key = keys[record.keyIdentifier], let summary = try? SealedHourlyPressure.hourly(in: record, openedWith: key) else {
            return .iPad
        }
        return summary.deviceFamily
    }

    // One here that doesn't open, or is sealed under a key not held, counts as the iPhone's, the
    // highest, so every barometer record of its hour that arrives is passed over, as before
    // families, and receiving fails no more often than it did.
    /// The device families of `summaries`, by the hour each is filed in.
    private func summedUpFamilies(of summaries: [SealedHourlyPressure]) -> [Int: Set<DeviceFamily>] {
        let keys = (try? keys(identifiedBy: summaries.map(\.keyIdentifier))) ?? [:]
        return summaries.reduce(into: [:]) { families, record in
            let opened = keys[record.keyIdentifier].flatMap { try? record.hourly(openedWith: $0) }
            families[record.hour, default: []].insert(opened?.deviceFamily ?? .iPhone)
        }
    }

    /// The device families of the summaries and the barometer's readings the store holds filed in
    /// `hour`; a summary that doesn't open counts as the iPhone's, a reading that doesn't open as
    /// none.
    ///
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read, or
    ///   ``PressureHistoryError/wrongDataKey`` when a record there is sealed under a key not held.
    private func barometerFamilies(in hour: Int) throws(PressureHistoryError) -> Set<DeviceFamily> {
        let filed = try records(filedIn: hour ... hour)
        let keys = try keys(identifiedBy: filed.keyIdentifiers)
        let dataKey = dataKey
        let readings = try Self.opened(filed.readings) { record throws(SealedRecordError) in
            try record.reading(openedWith: keys[record.keyIdentifier] ?? dataKey)
        }
        let summaries = summedUpFamilies(of: filed.summaries)[hour, default: []]
        return summaries.union(readings.compactMap { $0.value.source == .barometer ? $0.value.deviceFamily : nil })
    }

    /// Writes what was inserted and changed since the last save.
    ///
    /// - Throws: ``PressureHistoryError/cannotSave`` when the store can't be written; the changes
    ///   are then rolled back.
    private func save() throws(PressureHistoryError) {
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            let error = error as NSError
            Self.syncLogger.error("Saving failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }

    /// The records `descriptor` finds.
    ///
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read.
    private func fetch<Model: PersistentModel>(_ descriptor: FetchDescriptor<Model>) throws(PressureHistoryError) -> [Model] {
        do {
            return try modelContext.fetch(descriptor)
        } catch {
            let error = error as NSError
            Self.syncLogger.error("Fetching records failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotFetch
        }
    }
}

extension SealedPressureReading {
    /// The record as it travels to the person's other devices.
    var record: PressureHistoryRecord {
        PressureHistoryRecord(name: syncName, kind: .reading, hour: hour, keyIdentifier: keyIdentifier, sealed: sealed)
    }
}

extension SealedHourlyPressure {
    /// The record as it travels to the person's other devices.
    var record: PressureHistoryRecord {
        PressureHistoryRecord(name: syncName, kind: .hourly, hour: hour, keyIdentifier: keyIdentifier, sealed: sealed)
    }
}

extension Set<DeviceFamily> {
    /// Whether a record of these families stands as high as one of `family`: the iPhone's stands
    /// over either, the iPad's over the iPad's alone.
    fileprivate func standsOver(_ family: DeviceFamily) -> Bool {
        contains(.iPhone) || contains(family)
    }
}
