import BarometerService
import EnvelopeEncryption
import Foundation
import os
import SwiftData

// An actor because a ModelContext isn't Sendable and must be used from one place at a time: its
// own serial executor runs the context, so readings from any caller are sealed, written and read
// in turn, off the main actor. A Mutex would block a caller's thread for every SQLite round trip,
// which only pays if the hops ever cost more than the disk does.
// ModelActor by hand rather than @ModelActor, whose generated initializer takes the container
// alone, leaving no way to hand the actor its data key.
/// The store's one model context, which every read and write goes through, sealing each reading
/// with the store's data key and opening each with the key it names.
actor PressureHistoryModelActor: ModelActor {
    private static let logger = Logger(subsystem: "PressureHistory", category: "PressureHistoryModelActor")

    nonisolated let modelExecutor: any ModelExecutor
    nonisolated let modelContainer: ModelContainer
    /// The key every new record is sealed under.
    let dataKey: DataKey
    /// Where a key other than ``dataKey`` comes from, for a record sealed under one.
    private let dataKeys: any PressureHistoryDataKeySource
    // Kept once read, as each read of the Keychain unwraps every key held, and a page of records
    // under another key would otherwise read it once per page.
    /// The keys other than ``dataKey`` read so far, by identifier.
    private var otherKeys: [Data: DataKey] = [:]

    /// The model actor over `modelContainer`, sealing readings under `dataKey` and opening those
    /// sealed under another key with the one `dataKeys` gives.
    init(modelContainer: ModelContainer, dataKey: DataKey, dataKeys: any PressureHistoryDataKeySource) {
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
        self.modelContainer = modelContainer
        self.dataKey = dataKey
        self.dataKeys = dataKeys
    }

    /// The key each of `identifiers` names, ``dataKey`` among them without asking.
    ///
    /// - Throws: What ``PressureHistoryDataKeySource/dataKey(identifiedBy:)`` throws for one not
    ///   held: ``PressureHistoryError/wrongDataKey`` above all.
    func keys(identifiedBy identifiers: some Sequence<Data>) throws(PressureHistoryError) -> [Data: DataKey] {
        var keys = [dataKey.identifier: dataKey]
        for identifier in Set(identifiers) where keys[identifier] == nil {
            if let key = otherKeys[identifier] {
                keys[identifier] = key
                continue
            }
            let key = try dataKeys.dataKey(identifiedBy: identifier)
            otherKeys[identifier] = key
            keys[identifier] = key
        }
        return keys
    }

    /// Saves `readings`, or none of them.
    ///
    /// - Parameter readings: The readings to keep, in any order.
    /// - Throws: ``PressureHistoryError/cannotSave`` when they can't be sealed or the store can't
    ///   be written; the readings are then dropped.
    func append(_ readings: [PressureReading]) throws(PressureHistoryError) {
        let dataKey = dataKey
        // Every reading is sealed before any is inserted, so one that can't be leaves nothing
        // behind to roll back.
        let sealed = try readings.map { reading throws(PressureHistoryError) in
            try SealedPressureReading(reading, sealedWith: dataKey)
        }
        for reading in sealed {
            modelContext.insert(reading)
        }
        do {
            try modelContext.save()
        } catch {
            // Unsaved inserts would otherwise show up in later fetches and go out with the next
            // save, so a failed append would keep its readings after all.
            modelContext.rollback()
            let error = error as NSError
            Self.logger.error("Saving readings failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }

    /// The earliest hour in `hours` that a reading or an hourly summary is filed in, or nil when
    /// none is.
    ///
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read.
    func firstFiledHour(in hours: ClosedRange<Int>) throws(PressureHistoryError) -> Int? {
        let first = hours.lowerBound
        let last = hours.upperBound
        var readings = FetchDescriptor<SealedPressureReading>(
            predicate: #Predicate { $0.hour >= first && $0.hour <= last },
            sortBy: [SortDescriptor(\.hour)]
        )
        readings.fetchLimit = 1
        var summaries = FetchDescriptor<SealedHourlyPressure>(
            predicate: #Predicate { $0.hour >= first && $0.hour <= last },
            sortBy: [SortDescriptor(\.hour)]
        )
        summaries.fetchLimit = 1
        do {
            let hours = try modelContext.fetch(readings).map(\.hour) + modelContext.fetch(summaries).map(\.hour)
            return hours.min()
        } catch {
            let error = error as NSError
            Self.logger.error("Finding the next hour failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotFetch
        }
    }

    /// The readings filed in `hours` and taken within `interval`, and the hourly summaries filed
    /// in `hours` whose hour starts within it, oldest first.
    ///
    /// A record that was changed after it was sealed is left out, and logged, and so is an iPad's
    /// barometer reading or summary the iPhone's displaces
    /// (`removingTheIPadsWhereTheIPhoneRecorded()`) or located more than 2 km from the iPhone's
    /// nearest located fix within the hour (`removingTheIPadsAwayFromTheIPhone()`), judged against
    /// the hour either side of `hours` too.
    ///
    /// - Parameters:
    ///   - hours: The hours to read, counted from 1970.
    ///   - interval: The span of time to keep entries from, its start and end included.
    /// - Returns: The entries, in time order; those at the same moment in no set order.
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read, or
    ///   ``PressureHistoryError/wrongDataKey`` when a record in it was sealed under a key this device
    ///   doesn't hold, or what reading such a key throws.
    func entries(filedIn hours: ClosedRange<Int>, within interval: DateInterval) throws(PressureHistoryError) -> [PressureHistoryEntry] {
        let filed = try records(filedIn: hours)
        let page = try opened(filed, keys: try keys(identifiedBy: filed.keyIdentifiers))
        // The hour either side too, so an iPad's entry at a page's edge finds the iPhone's fixes
        // within the hour of it (LocationFixes.window) in the next page's hours; the entries
        // returned are this page's alone. Those hours are only looked at: a record there that can't
        // be opened is passed over, and is this page's neighbour's to answer for.
        let neighbours = [hours.lowerBound == .min ? nil : hours.lowerBound - 1, hours.upperBound == .max ? nil : hours.upperBound + 1]
            .compactMap(\.self)
            .flatMap { hour in (try? neighbouringEntries(filedIn: hour)) ?? [] }
        // The hours at the range's ends hold readings outside it too, so each is checked against
        // the exact time it opens with, once the iPhone's barometer has displaced the iPad's over
        // whole hours, as a page reads whole hours.
        return (page + neighbours)
            .removingTheIPadsWhereTheIPhoneRecorded()
            .removingTheIPadsAwayFromTheIPhone()
            // Each record is filed in the hour of its time, a reading's or a summary's start.
            .filter { hours.contains(SealedPressureReading.hour(of: $0.timestamp)) }
            .filter { $0.timestamp >= interval.start && $0.timestamp <= interval.end }
            .sorted { $0.timestamp < $1.timestamp }
    }

    /// The entries of `filed`, each opened under the key it names among `keys`, else this device's.
    ///
    /// - Throws: ``PressureHistoryError/wrongDataKey`` when a record was sealed under a key this
    ///   device doesn't hold.
    private func opened(_ filed: FiledRecords, keys: [Data: DataKey]) throws(PressureHistoryError) -> [PressureHistoryEntry] {
        let dataKey = dataKey
        let readings = try Self.opened(filed.readings) { record throws(SealedRecordError) in
            try record.reading(openedWith: keys[record.keyIdentifier] ?? dataKey)
        }
        let summaries = try Self.opened(filed.summaries) { record throws(SealedRecordError) in
            try record.hourly(openedWith: keys[record.keyIdentifier] ?? dataKey)
        }
        return readings.map { PressureHistoryEntry.reading($0.value) } + summaries.map { PressureHistoryEntry.hourly($0.value) }
    }

    /// The entries filed in `hour` that open under a key this device holds, the rest passed over.
    ///
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read.
    private func neighbouringEntries(filedIn hour: Int) throws(PressureHistoryError) -> [PressureHistoryEntry] {
        let filed = try records(filedIn: hour ... hour)
        let keys = (try? keys(identifiedBy: filed.keyIdentifiers)) ?? [dataKey.identifier: dataKey]
        let held = FiledRecords(
            readings: filed.readings.filter { keys[$0.keyIdentifier] != nil },
            summaries: filed.summaries.filter { keys[$0.keyIdentifier] != nil }
        )
        return (try? opened(held, keys: keys)) ?? []
    }

    /// The readings and hourly summaries filed in `hours`.
    ///
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read.
    func records(filedIn hours: ClosedRange<Int>) throws(PressureHistoryError) -> FiledRecords {
        let first = hours.lowerBound
        let last = hours.upperBound
        do {
            return FiledRecords(
                readings: try modelContext.fetch(FetchDescriptor<SealedPressureReading>(
                    predicate: #Predicate { $0.hour >= first && $0.hour <= last }
                )),
                summaries: try modelContext.fetch(FetchDescriptor<SealedHourlyPressure>(
                    predicate: #Predicate { $0.hour >= first && $0.hour <= last }
                ))
            )
        } catch {
            let error = error as NSError
            Self.logger.error("Fetching readings failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotFetch
        }
    }
}

extension PressureHistoryModelActor {
    // Paged outside the actor's isolation, each page a call on it, so other work runs between pages
    // and a cancelled read stops at the next one (DayPages.swift).
    /// The readings taken within `interval` and the hourly summaries of hours starting within it,
    /// oldest first, read a day of hours at a time.
    ///
    /// - Parameter interval: The span of time to read, its start and end included.
    /// - Returns: The entries, in time order; those at the same moment in no set order.
    /// - Throws: What ``entries(filedIn:within:)`` and ``firstFiledHour(in:)`` throw, or
    ///   `CancellationError` when the task is cancelled between pages.
    nonisolated func entries(in interval: DateInterval) async throws -> [PressureHistoryEntry] {
        let hours = SealedPressureReading.hour(of: interval.start) ... SealedPressureReading.hour(of: interval.end)
        return try await DayPages.visit(
            hours,
            firstFiledHour: { try await self.firstFiledHour(in: $0) },
            page: { try await self.entries(filedIn: $0, within: interval) }
        )
        .flatMap(\.self)
    }
}

/// The records filed in a range of hours, of each kind.
struct FiledRecords {
    /// The sealed readings.
    let readings: [SealedPressureReading]
    /// The sealed hourly summaries.
    let summaries: [SealedHourlyPressure]

    /// The identifier of the key each record names.
    var keyIdentifiers: [Data] {
        readings.map(\.keyIdentifier) + summaries.map(\.keyIdentifier)
    }
}

/// A record and what it held, opened.
struct OpenedRecord<Record, Value> {
    /// The record as the store keeps it.
    let record: Record
    /// What it held.
    let value: Value
}

extension PressureHistoryModelActor {
    // One damaged record is skipped rather than failing the whole range: a bit flipped in one row
    // would otherwise leave every chart over it unreadable for good. Another key's record still
    // fails the read, since that means the store holds another key's history (MT-36), which no
    // skipping makes whole. A record of a source this version doesn't know is left out quietly.
    /// Each of `records` opened with `open`, those changed after they were sealed left out and
    /// logged.
    ///
    /// - Throws: ``PressureHistoryError/wrongDataKey`` when a record was sealed under another key.
    static func opened<Record, Value>(
        _ records: [Record],
        with open: (Record) throws(SealedRecordError) -> Value?
    ) throws(PressureHistoryError) -> [OpenedRecord<Record, Value>] {
        var opened: [OpenedRecord<Record, Value>] = []
        for record in records {
            do throws(SealedRecordError) {
                if let value = try open(record) {
                    opened.append(OpenedRecord(record: record, value: value))
                }
            } catch .wrongDataKey {
                throw .wrongDataKey
            } catch {
                logger.notice("A damaged record was skipped")
            }
        }
        return opened
    }
}
