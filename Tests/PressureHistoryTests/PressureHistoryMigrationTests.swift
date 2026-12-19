import Afluent
import BarometerService
import CoreData
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// A store written before readings were sealed, by the test copies of those versions' models
// (PlaintextStoreVersions.swift), rewritten sealed the first time this version opens it. Each test
// keeps its stores in a directory of its own under the temporary directory, removed in a `defer`
// however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryMigrationTests {
    @Test func aStoreWrittenInTheClearComesBackWholeAndKeepsNoneOfItInTheClear() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let kilopascals = 101.987
        let latitude = 47.61
        let longitude = -122.33
        let timestamp = Date(timeIntervalSince1970: 1_765_432_123.5)
        let made = DataKey()
        // No key yet; once made, it is the one kept.
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey().willReturn(made)
            .makeDataKey(for: .any).willReturn(made)
        // Each value as SQLite or a text encoding would write it: the double's bytes in either
        // order, and its decimal digits.
        func encodings(of value: Double) -> [Data] {
            [
                withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) },
                withUnsafeBytes(of: value.bitPattern.littleEndian) { Data($0) },
                Data(String(value).utf8)
            ]
        }
        func valuesInTheClear() throws -> [Double] {
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            let bytes = try files.map { try Data(contentsOf: $0) }
            return [kilopascals, latitude, longitude, timestamp.timeIntervalSinceReferenceDate].filter { value in
                encodings(of: value).contains { needle in bytes.contains { $0.range(of: needle) != nil } }
            }
        }
        let expectedBefore = [kilopascals, latitude, longitude, timestamp.timeIntervalSinceReferenceDate]
        let expectedReadings = [
            PressureReading(
                pressure: Measurement(value: kilopascals, unit: .kilopascals),
                timestamp: timestamp,
                source: .barometer,
                location: Coordinate(latitude: latitude, longitude: longitude)
            ),
            PressureReading(
                pressure: Measurement(value: 100.5, unit: .kilopascals),
                timestamp: timestamp.addingTimeInterval(7_200),
                source: .barometer
            )
        ]
        let expectedAfter: [Double] = []
        var actualBefore: [Double] = []
        var actualReadings: [PressureReading] = []
        var actualAfter: [Double] = [kilopascals]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let configuration = ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                let container = try ModelContainer(for: LocationVersion.StoredPressureReading.self, configurations: configuration)
                let context = ModelContext(container)
                context.insert(LocationVersion.StoredPressureReading(
                    kilopascals: kilopascals,
                    timestamp: timestamp,
                    source: "barometer",
                    latitude: latitude,
                    longitude: longitude
                ))
                context.insert(LocationVersion.StoredPressureReading(
                    kilopascals: 100.5,
                    timestamp: timestamp.addingTimeInterval(7_200),
                    source: "barometer",
                    latitude: nil,
                    longitude: nil
                ))
                try context.save()
            }
            // The scan finds what a store in the clear holds, so finding nothing later means something.
            actualBefore = try valuesInTheClear()

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actualReadings = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                actualAfter = try valuesInTheClear()
            }
        }

        #expect(actualBefore == expectedBefore)
        #expect(actualReadings == expectedReadings)
        #expect(actualAfter == expectedAfter)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aMigratedStoreOpensAgainSealedAndTakesNewReadings() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let added = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 2),
            source: .barometer
        )
        let expectedReadings = [
            PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer,
                location: Coordinate(latitude: 40.71, longitude: -74.01)
            ),
            added
        ]
        let expectedFiles = ["PressureHistory.store", "PressureHistory.store-shm", "PressureHistory.store-wal"]
        var actualReadings: [PressureReading] = []
        var actualFiles: [String] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let configuration = ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                let container = try ModelContainer(for: LocationVersion.StoredPressureReading.self, configurations: configuration)
                let context = ModelContext(container)
                context.insert(LocationVersion.StoredPressureReading(
                    kilopascals: 100.9,
                    timestamp: Date(timeIntervalSince1970: 1),
                    source: "barometer",
                    latitude: 40.71,
                    longitude: -74.01
                ))
                try context.save()
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                _ = try await Container.pressureHistoryFileStore(url).readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }

            actualReadings = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([added]).execute()
                let readings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
                return readings
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualFiles == expectedFiles)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aSealedCopyLeftBesideAStoreThatWentIsPutInItsPlace() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        // A rewrite cut short after the store in the clear went, before its copy took its place.
        let copy = directory.appending(path: "PressureHistory.store-sealing")
        let reading = PressureReading(
            pressure: Measurement(value: 100.9, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedReadings = [reading]
        let expectedFiles = ["PressureHistory.store", "PressureHistory.store-shm", "PressureHistory.store-wal"]
        var actualReadings: [PressureReading] = []
        var actualFiles: [String] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(copy).append([reading]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actualReadings = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualFiles == expectedFiles)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aCopyLeftBesideAStoreStillInTheClearIsMadeAgainFromTheStore() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        // A rewrite cut short while the copy was being written: the store in the clear still stands.
        let copy = directory.appending(path: "PressureHistory.store-sealing")
        let partial = PressureReading(
            pressure: Measurement(value: 99.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 5),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedReadings = [
            PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer
            )
        ]
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let configuration = ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                let container = try ModelContainer(for: FirstVersion.StoredPressureReading.self, configurations: configuration)
                let context = ModelContext(container)
                context.insert(FirstVersion.StoredPressureReading(kilopascals: 100.9, timestamp: Date(timeIntervalSince1970: 1), source: "barometer"))
                try context.save()
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(copy).append([partial]).execute()
            }

            actualReadings = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreWrittenInTheClearWithNoKeyKeptMakesOneOnce() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let made = DataKey()
        // No key yet; once made, it is the one kept.
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey().willReturn(made)
            .makeDataKey(for: .any).willReturn(made)
        let expected = [
            PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer
            )
        ]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let configuration = ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                let container = try ModelContainer(for: FirstVersion.StoredPressureReading.self, configurations: configuration)
                let context = ModelContext(container)
                context.insert(FirstVersion.StoredPressureReading(kilopascals: 100.9, timestamp: Date(timeIntervalSince1970: 1), source: "barometer"))
                try context.save()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        verify(dataKeys).makeDataKey(for: .any).called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreWhoseModelCannotBeReadThrowsCannotOpenStoreAndNothingIsMovedOrDestroyed() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        // A complete sealed copy beside a store that can't be read: not taken for a store that went.
        let copy = directory.appending(path: "PressureHistory.store-sealing")
        let unreadable = Data("not a store".utf8)
        let reading = PressureReading(
            pressure: Measurement(value: 100.9, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedError = PressureHistoryError.cannotOpenStore
        var expectedFiles: [String] = []
        let expectedStore = unreadable
        var actualError: PressureHistoryError?
        var actualFiles: [String] = []
        var actualStore = Data()
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(copy).append([reading]).execute()
            }
            try unreadable.write(to: url)
            expectedFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()

            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    _ = try await Container.pressureHistoryFileStore(url)
                        .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                        .execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }
            }
            actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            actualStore = try Data(contentsOf: url)
        }

        #expect(actualError == expectedError)
        #expect(actualFiles == expectedFiles)
        #expect(actualStore == expectedStore)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func anUnfinishedCopyBesideAStoreInTheClearIsThrownAwayAndTheRewriteStartsOver() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        // A rewrite cut short while the copy was being written, under its unfinished name.
        let unfinished = directory.appending(path: "PressureHistory.store-sealing-unfinished")
        let partial = PressureReading(
            pressure: Measurement(value: 99.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 5),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedReadings = [
            PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer
            )
        ]
        let expectedFiles = ["PressureHistory.store", "PressureHistory.store-shm", "PressureHistory.store-wal"]
        var actualReadings: [PressureReading] = []
        var actualFiles: [String] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let configuration = ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                let container = try ModelContainer(for: FirstVersion.StoredPressureReading.self, configurations: configuration)
                let context = ModelContext(container)
                context.insert(FirstVersion.StoredPressureReading(kilopascals: 100.9, timestamp: Date(timeIntervalSince1970: 1), source: "barometer"))
                try context.save()
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(unfinished).append([partial]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actualReadings = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualFiles == expectedFiles)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func anUnfinishedCopyWhereNoStoreIsIsNeverPutInItsPlace() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        // A copy cut short under its unfinished name, beside no store: it may hold only part of
        // what the store held, so it never looks like a whole copy.
        let unfinished = directory.appending(path: "PressureHistory.store-sealing-unfinished")
        let partial = PressureReading(
            pressure: Measurement(value: 99.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 5),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedReadings: [PressureReading] = []
        let expectedFiles = ["PressureHistory.store", "PressureHistory.store-shm", "PressureHistory.store-wal"]
        var actualReadings: [PressureReading] = [partial]
        var actualFiles: [String] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(unfinished).append([partial]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actualReadings = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualFiles == expectedFiles)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aCopyBesideASealedStoreIsThrownAwayAndTheStoreKept() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let copy = directory.appending(path: "PressureHistory.store-sealing")
        let kept = PressureReading(
            pressure: Measurement(value: 100.9, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let stale = PressureReading(
            pressure: Measurement(value: 99.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 5),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedReadings = [kept]
        let expectedFiles = ["PressureHistory.store", "PressureHistory.store-shm", "PressureHistory.store-wal"]
        var actualReadings: [PressureReading] = []
        var actualFiles: [String] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([kept]).execute()
                try await Container.pressureHistoryFileStore(copy).append([stale]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actualReadings = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualFiles == expectedFiles)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreSetAsideByARewriteCutShortIsRemovedOnTheNextOpen() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        // A store in the clear set aside to be destroyed by an earlier rewrite, beside a store in
        // the clear: it goes before anything else, so the rewrite can set this one aside in turn.
        let setAside = directory.appending(path: "PressureHistory.store-discarded")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedReadings = [
            PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer
            )
        ]
        let expectedFiles = ["PressureHistory.store", "PressureHistory.store-shm", "PressureHistory.store-wal"]
        var actualReadings: [PressureReading] = []
        var actualFiles: [String] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for file in [url, setAside] {
                let configuration = ModelConfiguration("PressureHistory", url: file, cloudKitDatabase: .none)
                let container = try ModelContainer(for: FirstVersion.StoredPressureReading.self, configurations: configuration)
                let context = ModelContext(container)
                context.insert(FirstVersion.StoredPressureReading(kilopascals: 100.9, timestamp: Date(timeIntervalSince1970: 1), source: "barometer"))
                try context.save()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actualReadings = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualFiles == expectedFiles)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aCopyCutShortMovingIntoPlaceIsMovedAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let copy = directory.appending(path: "PressureHistory.store-sealing")
        let sealer = FileManager.default.temporaryDirectory
            .appending(path: "PressureHistoryTests-\(UUID().uuidString)")
            .appending(path: "Sealer.store")
        let reading = PressureReading(
            pressure: Measurement(value: 100.9, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedReadings = [reading]
        let expectedFiles = ["PressureHistory.store", "PressureHistory.store-shm", "PressureHistory.store-wal"]
        var actualReadings: [PressureReading] = []
        var actualFiles: [String] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            defer { try? FileManager.default.removeItem(at: sealer.deletingLastPathComponent()) }
            // The reading is sealed by the store in a file of its own, then written into the copy
            // through Core Data with this version's model (PlaintextStoreVersions.swift), whose
            // `remove` closes the copy and checkpoints its write-ahead log before the files move.
            // A SwiftData container closes on a schedule of its own after it goes, so a copy
            // written through one can still hold its reading only in the log when the files move,
            // and the log at the store's place is thrown away (MT-43; the migration's own write
            // is MT-44).
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(sealer).append([reading]).execute()
            }
            do {
                // Plain values rather than the model objects, which aren't Sendable, to cross into
                // Core Data's queue.
                let sealed = try ModelContext(ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: sealer, cloudKitDatabase: .none)
                ))
                .fetch(FetchDescriptor<SealedVersion.SealedPressureReading>())
                .map { (hour: $0.hour, keyIdentifier: $0.keyIdentifier, sealed: $0.sealed) }
                // The readings' model alone, as copies were written before hourly summaries: the
                // store then opens it by lightweight migration, which adds the summaries' table.
                let model = try #require(NSManagedObjectModel.makeManagedObjectModel(for: [SealedVersion.SealedPressureReading.self]))
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
                let store = try coordinator.addPersistentStore(type: .sqlite, at: copy)
                let context = NSManagedObjectContext(.privateQueue)
                context.persistentStoreCoordinator = coordinator
                try context.performAndWait {
                    for record in sealed {
                        let object = NSEntityDescription.insertNewObject(forEntityName: "SealedPressureReading", into: context)
                        object.setValue(record.hour, forKey: "hour")
                        object.setValue(record.keyIdentifier, forKey: "keyIdentifier")
                        object.setValue(record.sealed, forKey: "sealed")
                    }
                    try context.save()
                }
                try coordinator.remove(store)
            }
            // The copy's write-ahead log and shared memory moved into the store's place, its main
            // file not yet.
            for suffix in ["-wal", "-shm"] {
                try FileManager.default.moveItem(
                    at: directory.appending(path: "PressureHistory.store-sealing" + suffix),
                    to: directory.appending(path: "PressureHistory.store" + suffix)
                )
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actualReadings = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualFiles == expectedFiles)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
