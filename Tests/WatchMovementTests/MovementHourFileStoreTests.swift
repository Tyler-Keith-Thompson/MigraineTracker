import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import Synchronization
import Testing
@testable import WatchMovement

// The store in a file, under the data key a mocked data key store gives; the crypto is real. Each
// test keeps its file in a directory of its own under the temporary directory, removed in a `defer`.
// Hours count from 2026-12-16 00:00 UTC.
@Suite(.timeLimit(.minutes(1)))
struct MovementHourFileStoreTests {
    @Test func hoursKeptAreReadBackByTheStoreOpenedAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Nested/MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let clock = MockWallClock()
        given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
        let key = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(key)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let first = ReceivedMovementHour(
            hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 24.123456789, stillMinutes: 12, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )
        let second = ReceivedMovementHour(
            hour: MovementHour(start: midnight.addingTimeInterval(3_600), recordedSeconds: 1_800, meanMovement: 0, stillMinutes: 30, isWorn: false),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )
        let expected = [first, second]

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            try await Container.movementHourFileStore(url).keep([first]).execute()
            try await Container.movementHourFileStore(url).keep([second]).execute()
        }
        let actual = try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            return try await Container.movementHourFileStore(url).hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
        }

        #expect(actual == expected)
    }

    // Movement is health data: neither a field's name nor a figure, as text or as a double's bytes in
    // either order, is in the clear on the disk; and a backup restored to another device would hold
    // hours nothing opens, so the file stays out of them.
    @Test func theFileHoldsNoHourInTheClearAndIsLeftOutOfBackups() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let clock = MockWallClock()
        given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let movement = 24.123456789
        let hour = ReceivedMovementHour(
            hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: movement, stillMinutes: 12, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )
        let clear: [Data] = [
            Data("24.12".utf8), Data("meanMovement".utf8), Data("isWorn".utf8), Data("recordedSeconds".utf8), Data("receivedAt".utf8),
            withUnsafeBytes(of: movement.bitPattern.bigEndian) { Data($0) }, withUnsafeBytes(of: movement.bitPattern.littleEndian) { Data($0) }
        ]

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            try await Container.movementHourFileStore(url).keep([hour]).execute()
        }
        let file = try Data(contentsOf: url)
        let isExcluded = try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup

        #expect(!file.isEmpty)
        #expect(clear.allSatisfy { file.firstRange(of: $0) == nil })
        #expect(isExcluded == true)
    }

    // No person waits on an hour, so it makes a key only when the creation gate lets the app's own
    // records make one.
    @Test func theFirstHourMakesTheKeyAsTheAppsOwnRecords() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let clock = MockWallClock()
        given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .value(.background)).willReturn(DataKey())
        let hour = ReceivedMovementHour(
            hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            try await Container.movementHourFileStore(url).keep([hour]).execute()
        }

        verify(dataKeys).makeDataKey(for: .value(.background)).called(.once)
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    // Another store made the key between this one's read and its making: the hour is sealed under it.
    @Test func aKeyAnotherStoreMadeFirstIsTheOneUsed() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let clock = MockWallClock()
        given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
        let key = DataKey()
        let reads = Mutex(0)
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willProduce { () throws(DataKeyError) in
                let read = reads.withLock { count in
                    count += 1
                    return count
                }
                guard read > 1 else { throw .missing }
                return key
            }
            .makeDataKey(for: .any).willThrow(DataKeyError.alreadyExists)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let hour = ReceivedMovementHour(
            hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            try await Container.movementHourFileStore(url).keep([hour]).execute()
        }
        let actual = try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            return try await Container.movementHourFileStore(url).hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
        }

        #expect(actual == [hour])
    }

    // An hour 401 days old isn't kept, so it is nothing to keep either.
    @Test func aStoreThatHoldsNothingReadsAsEmptyAndKeepingNothingMakesNoKeyAndNoFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let clock = MockWallClock()
        given(clock).now.willReturn(midnight.addingTimeInterval(401 * 24 * 3_600))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(DataKeyError.missing)
        let tooOld = ReceivedMovementHour(
            hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )

        let actual = try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.movementHourFileStore(url)
            try await sut.keep([]).execute()
            try await sut.keep([tooOld]).execute()
            return try await sut.hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
        }

        #expect(actual.isEmpty)
        verify(dataKeys).dataKey().called(.never)
        verify(dataKeys).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // While another device's key may still come, or the Keychain is locked, the hour waits in memory,
    // is read back with the rest, and the next keep writes it once a key can be had. The failed keep
    // counts in the revision, as a read now gives the hour.
    @Test(arguments: [DataKeyError.awaitingSharedKey, .locked])
    func anHourKeptWhileTheKeyCantBeHadWaitsAndIsWrittenNextTime(failure: DataKeyError) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let clock = MockWallClock()
        given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
        let key = DataKey()
        let available = Mutex(false)
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willProduce { () throws(DataKeyError) in
                guard available.withLock({ $0 }) else { throw failure == .awaitingSharedKey ? .missing : failure }
                return key
            }
            .makeDataKey(for: .any).willThrow(failure)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let waiting = ReceivedMovementHour(
            hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )
        let later = ReceivedMovementHour(
            hour: MovementHour(start: midnight.addingTimeInterval(3_600), recordedSeconds: 3_600, meanMovement: 30, stillMinutes: 2, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )
        let everything = DateInterval(start: .distantPast, end: .distantFuture)

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.movementHourFileStore(url)
            await #expect(throws: MovementHourStoreError.dataKeyUnavailable) { try await sut.keep([waiting]).execute() }
            let actualWaiting = try await sut.hours(in: everything).execute()
            #expect(actualWaiting == [waiting])
            #expect(sut.revision == 1)
            #expect(!FileManager.default.fileExists(atPath: url.path))
            available.withLock { $0 = true }

            try await sut.keep([later]).execute()
        }
        let actual = try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            return try await Container.movementHourFileStore(url).hours(in: everything).execute()
        }

        #expect(actual == [waiting, later])
    }

    // No hour is kept after the first two. A second past the older one's 400 days a read leaves it out and
    // out of the file, and the newer one goes the same way an hour on. No read counts in the revision, so a
    // reader that compares it isn't sent back to read again by its own read.
    @Test func hoursPastTheirFourHundredDaysAreNeverReadAndLeaveTheFileWithNoLaterKeep() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let now = Mutex(midnight.addingTimeInterval(24 * 3_600))
        let clock = MockWallClock()
        given(clock).now.willProduce { now.withLock { $0 } }
        let key = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(key)
        let hours = (0 ..< 2).map { hour in
            ReceivedMovementHour(
                hour: MovementHour(
                    start: midnight.addingTimeInterval(Double(hour) * 3_600), recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true
                ),
                receivedAt: midnight.addingTimeInterval(9 * 3_600)
            )
        }
        let everything = DateInterval(start: .distantPast, end: .distantFuture)

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.movementHourFileStore(url)
            try await sut.keep(hours).execute()
            now.withLock { $0 = midnight.addingTimeInterval(34_560_001) }
            let actualPastTheFirst = try await sut.hours(in: everything).execute()
            let fileThen = try MovementHourStorage.file(url).read().map { $0.opened(with: key) }
            now.withLock { $0 += 3_600 }
            let actualPastBoth = try await sut.hours(in: everything).execute()
            let fileAtLast = try MovementHourStorage.file(url).read()

            #expect(actualPastTheFirst == [hours[1]])
            #expect(fileThen == [hours[1]])
            #expect(actualPastBoth.isEmpty)
            #expect(fileAtLast.isEmpty)
            #expect(sut.revision == 1)
        }
    }

    // Read from the file itself, as a read of the store would take the expired hour out too.
    @Test func aKeepTakesTheHoursPastTheirFourHundredDaysOutOfTheFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let now = Mutex(midnight.addingTimeInterval(24 * 3_600))
        let clock = MockWallClock()
        given(clock).now.willProduce { now.withLock { $0 } }
        let key = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(key)
        let hours = (0 ..< 2).map { hour in
            ReceivedMovementHour(
                hour: MovementHour(
                    start: midnight.addingTimeInterval(Double(hour) * 3_600), recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true
                ),
                receivedAt: midnight.addingTimeInterval(9 * 3_600)
            )
        }

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.movementHourFileStore(url)
            try await sut.keep([hours[0]]).execute()
            now.withLock { $0 = midnight.addingTimeInterval(34_560_001) }
            try await sut.keep([hours[1]]).execute()
        }
        let actual = try MovementHourStorage.file(url).read().map { $0.opened(with: key) }

        #expect(actual == [hours[1]])
    }

    // The directory is swapped for a file, so nothing can be written there: the read still gives what
    // hasn't expired, and the next one, the directory back, takes the expired hour out.
    @Test func aReadThatCantWriteTheRestBackGivesThemAndTheNextOneTriesAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let now = Mutex(midnight.addingTimeInterval(24 * 3_600))
        let clock = MockWallClock()
        given(clock).now.willProduce { now.withLock { $0 } }
        let key = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(key)
        let hours = (0 ..< 2).map { hour in
            ReceivedMovementHour(
                hour: MovementHour(
                    start: midnight.addingTimeInterval(Double(hour) * 3_600), recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true
                ),
                receivedAt: midnight.addingTimeInterval(9 * 3_600)
            )
        }
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [hours[1]]

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.movementHourFileStore(url)
            try await sut.keep(hours).execute()
            now.withLock { $0 = midnight.addingTimeInterval(34_560_001) }
            try FileManager.default.removeItem(at: directory)
            try Data().write(to: directory)
            let actualWhileItFails = try await sut.hours(in: everything).execute()
            try FileManager.default.removeItem(at: directory)
            let actual = try await sut.hours(in: everything).execute()
            let file = try MovementHourStorage.file(url).read().map { $0.opened(with: key) }

            #expect(actualWhileItFails == expected)
            #expect(actual == expected)
            #expect(file == expected)
        }
    }

    // An hour that waits in memory expires there too.
    @Test func anHourWaitingInMemoryIsNeverReadPastItsFourHundredDays() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let now = Mutex(midnight.addingTimeInterval(24 * 3_600))
        let clock = MockWallClock()
        given(clock).now.willProduce { now.withLock { $0 } }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(DataKeyError.locked)
        let hour = ReceivedMovementHour(
            hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.movementHourFileStore(url)
            await #expect(throws: MovementHourStoreError.dataKeyUnavailable) { try await sut.keep([hour]).execute() }
            now.withLock { $0 = midnight.addingTimeInterval(34_560_001) }

            let actual = try await sut.hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual.isEmpty)
        }
    }

    // The keys held can't be read for now: the read fails rather than passing the hour over, and the
    // next one that can finds it.
    @Test func hoursWhoseKeyCantBeReadForNowFailTheReadAndAreThereOnceItCan() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let key = DataKey()
        let hour = ReceivedMovementHour(
            hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )
        try MovementHourStorage.file(url).write([SealedMovementHour(hour, sealedWith: key)])
        let available = Mutex(false)
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey(identifiedBy: .value(key.identifier)).willProduce { _ throws(DataKeyError) in
            guard available.withLock({ $0 }) else { throw .locked }
            return key
        }
        let clock = MockWallClock()
        given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.movementHourFileStore(url)
            let everything = DateInterval(start: .distantPast, end: .distantFuture)
            await #expect(throws: MovementHourStoreError.dataKeyUnavailable) { _ = try await sut.hours(in: everything).execute() }
            available.withLock { $0 = true }

            let actual = try await sut.hours(in: everything).execute()

            #expect(actual == [hour])
        }
    }

    // A directory where the file should be exists and can't be read as one.
    @Test func aFileThatCantBeReadThrowsCannotRead() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        await withTestContainer {
            Container.movementHourFileStore.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { MockDataKeyStore() }
            let sut = Container.movementHourFileStore(directory)

            await #expect(throws: MovementHourStoreError.cannotRead) {
                _ = try await sut.hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }
    }

    // A file where the directory should be: none can be made there. The hour waits in memory.
    @Test func aFileThatCantBeWrittenThrowsCannotSaveAndTheHourWaits() async throws {
        let blocker = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: blocker) }
        try Data().write(to: blocker)
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let clock = MockWallClock()
        given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let hour = ReceivedMovementHour(
            hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )

        try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.movementHourFileStore(blocker.appending(path: "MovementHours.store"))
            await #expect(throws: MovementHourStoreError.cannotSave) { try await sut.keep([hour]).execute() }

            let actual = try await sut.hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == [hour])
        }
    }

    // A figure no JSON holds can't be encoded, so nothing is sealed and no file is made.
    @Test func anHourThatCantBeSealedThrowsCannotSave() throws {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let hour = ReceivedMovementHour(
            hour: MovementHour(start: start, recordedSeconds: 3_600, meanMovement: .nan, stillMinutes: 12, isWorn: true),
            receivedAt: start.addingTimeInterval(9 * 3_600)
        )

        #expect(throws: MovementHourStoreError.cannotSave) { try SealedMovementHour(hour, sealedWith: DataKey()) }
    }

    @Test func aDamagedFileReadsAsEmptyAndTheNextHourReplacesIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "MovementHours.store")
        try Data("not a property list of hours".utf8).write(to: url)
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let clock = MockWallClock()
        given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
        let key = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(key)
        let hour = ReceivedMovementHour(
            hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true),
            receivedAt: midnight.addingTimeInterval(9 * 3_600)
        )

        let before = try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.movementHourFileStore(url)
            let before = try await sut.hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            try await sut.keep([hour]).execute()
            return before
        }
        let actual = try MovementHourStorage.file(url).read().map { $0.opened(with: key) }

        #expect(before.isEmpty)
        #expect(actual == [hour])
    }

    // Passed over: one with a byte changed, one sealed for another purpose, and one under a key this
    // device doesn't hold, or holds and can't unwrap. The one left whole is read.
    @Test func anHourThatDoesntOpenIsPassedOverAndTheRestAreRead() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WatchMovementTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MovementHours.store")
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let key = DataKey()
        let gone = DataKey()
        let broken = DataKey()
        let hours = (0 ..< 5).map { hour in
            ReceivedMovementHour(
                hour: MovementHour(
                    start: midnight.addingTimeInterval(Double(hour) * 3_600), recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 12, isWorn: true
                ),
                receivedAt: midnight.addingTimeInterval(9 * 3_600)
            )
        }
        let whole = try SealedMovementHour(hours[0], sealedWith: key)
        var tampered = try SealedMovementHour(hours[1], sealedWith: key).sealed
        tampered[tampered.count / 2] ^= 1
        let elsewhere = try key.seal(JSONEncoder().encode(hours[2]), authenticating: Data("SharedItem".utf8))
        let file: [String: Any] = ["hours": [
            ["keyIdentifier": key.identifier, "sealed": tampered],
            ["keyIdentifier": key.identifier, "sealed": elsewhere],
            ["keyIdentifier": gone.identifier, "sealed": try SealedMovementHour(hours[3], sealedWith: gone).sealed],
            ["keyIdentifier": broken.identifier, "sealed": try SealedMovementHour(hours[4], sealedWith: broken).sealed],
            ["keyIdentifier": key.identifier, "sealed": whole.sealed]
        ]]
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: file, format: .binary, options: 0).write(to: url)
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
            .dataKey(identifiedBy: .value(gone.identifier)).willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .value(broken.identifier)).willThrow(DataKeyError.cannotUnwrap)
        let clock = MockWallClock()
        given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
        let expected = [hours[0]]

        let actual = try await withTestContainer {
            Container.movementHourFileStore.useProduction()
            Container.migraineLogClock.register { clock }
            Container.dataKeyStore.register { dataKeys }
            return try await Container.movementHourFileStore(url).hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
        }

        #expect(actual == expected)
    }
}
