import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// The sealed copy the migration writes holds every reading in its main file, so the write-ahead
// log a crash can leave at the store's place, which the next open throws away, holds none of them.
// Each test writes a store in the clear with the version before sealing (PlaintextStoreVersions.swift),
// lets the migration seal it, then takes the sealed store's files apart as a crash could leave them.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryMigrationCheckpointTests {
    @Test func theSealedCopysMainFileAloneHoldsEveryReading() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let mainFileOnly = directory.appending(path: "MainFileOnly").appending(path: "PressureHistory.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let expectedReadings = (0..<3).map { index in
            PressureReading(
                pressure: Measurement(value: 100 + Double(index) / 10, unit: .kilopascals),
                timestamp: timestamp.addingTimeInterval(Double(index) * 3_600),
                source: .barometer
            )
        }
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: mainFileOnly.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                let configuration = ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                let context = try ModelContext(ModelContainer(for: LocationVersion.StoredPressureReading.self, configurations: configuration))
                for index in 0..<3 {
                    context.insert(LocationVersion.StoredPressureReading(
                        kilopascals: 100 + Double(index) / 10,
                        timestamp: timestamp.addingTimeInterval(Double(index) * 3_600),
                        source: "barometer",
                        latitude: nil,
                        longitude: nil
                    ))
                }
                try context.save()
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                _ = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
            // The sealed store's main file, without the write-ahead log and shared memory beside it.
            try FileManager.default.copyItem(at: url, to: mainFileOnly)

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actualReadings = try await Container.pressureHistoryFileStore(mainFileOnly)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actualReadings == expectedReadings)
    }

    @Test func aCrashAfterTheCopysLogMovedButBeforeItsMainFileLosesNoReading() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let migrated = directory.appending(path: "Migrated").appending(path: "PressureHistory.store")
        let crashed = directory.appending(path: "Crashed")
        let url = crashed.appending(path: "PressureHistory.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let expectedReadings = (0..<3).map { index in
            PressureReading(
                pressure: Measurement(value: 100 + Double(index) / 10, unit: .kilopascals),
                timestamp: timestamp.addingTimeInterval(Double(index) * 3_600),
                source: .barometer
            )
        }
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: migrated.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: crashed, withIntermediateDirectories: true)
            do {
                let configuration = ModelConfiguration("PressureHistory", url: migrated, cloudKitDatabase: .none)
                let context = try ModelContext(ModelContainer(for: LocationVersion.StoredPressureReading.self, configurations: configuration))
                for index in 0..<3 {
                    context.insert(LocationVersion.StoredPressureReading(
                        kilopascals: 100 + Double(index) / 10,
                        timestamp: timestamp.addingTimeInterval(Double(index) * 3_600),
                        source: "barometer",
                        latitude: nil,
                        longitude: nil
                    ))
                }
                try context.save()
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                _ = try await Container.pressureHistoryFileStore(migrated)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
            // What a crash partway through moving the copy into place leaves: the copy's write-ahead
            // log and shared memory already under the store's name, its main file still the copy.
            try FileManager.default.copyItem(at: migrated, to: crashed.appending(path: "PressureHistory.store-sealing"))
            for suffix in ["-wal", "-shm"] {
                try FileManager.default.copyItem(
                    at: migrated.deletingLastPathComponent().appending(path: "PressureHistory.store" + suffix),
                    to: crashed.appending(path: "PressureHistory.store" + suffix)
                )
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actualReadings = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actualReadings == expectedReadings)
    }
}
