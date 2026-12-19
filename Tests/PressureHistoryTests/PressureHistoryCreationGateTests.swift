import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineTrackerTestSupport
import Mockable
import PressureHistory
import Testing

// While the creation gate is held the history makes no data key: a reading is something the app
// keeps on its own, which waits until key sharing has looked for another device's key. A history that
// holds nothing, read or changed meanwhile, answers as an empty one without a key. The data key
// store is the real one, over a mocked Keychain that keeps its items in a KeychainItems
// (MigraineTrackerTestSupport). Each test keeps its store in a directory of its own under the
// temporary directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryCreationGateTests {
    @Test func aReadingAppendedWhileTheGateIsHeldMakesNoKeyAndThrowsDataKeyUnavailable() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expected = PressureHistoryError.dataKeyUnavailable
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            actual = await #expect(throws: PressureHistoryError.self) {
                try await withTestContainer {
                    Container.envelopeEncryptionKeychain.register { keychain }
                    Container.dataKeyCreationGate.register { gate }
                    Container.dataKeyStore.useProduction()
                    Container.pressureHistoryFileStore.useProduction()
                    try await Container.pressureHistoryFileStore(url).append([reading]).execute()
                }
            }
        }

        #expect(actual == expected)
        #expect(items["dataKey"] == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func everyCallButKeepingOnANewHistoryWhileTheGateIsHeldAnswersAsAnEmptyHistoryAndMakesNoKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expectedReadings: [PressureReading] = []
        let expectedEntries: [PressureHistoryEntry] = []
        let expectedCompaction = PressureHistoryCompaction.unchanged
        let expectedRecords: [PressureHistoryRecord] = []
        var actualReadings: [PressureReading]?
        var actualEntries: [PressureHistoryEntry]?
        var actualCompaction: PressureHistoryCompaction?
        var actualRecords: [PressureHistoryRecord]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.pressureHistoryFileStore.useProduction()
                let sut = Container.pressureHistoryFileStore(url)
                let everything = DateInterval(start: .distantPast, end: .distantFuture)
                actualReadings = try await sut.readings(in: everything).execute()
                actualEntries = try await sut.entries(in: everything).execute()
                actualCompaction = try await sut.compact(now: Date(timeIntervalSince1970: 1_000_000_000)).execute()
                try await sut.removeAll().execute()
                try await sut.markAllUnsynced().execute()
                try await sut.markSynced([]).execute()
                actualRecords = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualEntries == expectedEntries)
        #expect(actualCompaction == expectedCompaction)
        #expect(actualRecords == expectedRecords)
        #expect(items["dataKey"] == nil)
        verify(keychain).add(.any, account: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The empty read keeps nothing open: the append still waits on the gate, then once it opens
    // makes the key and opens the history under it.
    @Test func aReadingAppendedAfterAnEmptyReadIsKeptOnceTheGateOpens() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expectedBefore: [PressureReading] = []
        let expectedError = PressureHistoryError.dataKeyUnavailable
        let expectedAfter = [reading]
        var actualBefore: [PressureReading]?
        var actualError: PressureHistoryError?
        var actualAfter: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.pressureHistoryFileStore.useProduction()
                let sut = Container.pressureHistoryFileStore(url)
                let everything = DateInterval(start: .distantPast, end: .distantFuture)
                actualBefore = try await sut.readings(in: everything).execute()
                do {
                    try await sut.append([reading]).execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }
                gate.open()
                try await sut.append([reading]).execute()
                actualAfter = try await sut.readings(in: everything).execute()
            }
        }

        #expect(actualBefore == expectedBefore)
        #expect(actualError == expectedError)
        #expect(actualAfter == expectedAfter)
        #expect(items["dataKey"] != nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Opened under the key held, the store is kept open: the second read asks for the key no more.
    // A mocked data key store here, which counts the reads.
    @Test func aNewHistoryReadWhileAKeyIsHeldOpensOnceUnderIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(DataKey())
            .makeDataKey(for: .any).willReturn(DataKey())
        let expected: [[PressureReading]] = [[], []]
        var actual: [[PressureReading]] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.dataKeyStore.register { dataKeys }
                Container.pressureHistoryFileStore.useProduction()
                let sut = Container.pressureHistoryFileStore(url)
                let everything = DateInterval(start: .distantPast, end: .distantFuture)
                actual.append(try await sut.readings(in: everything).execute())
                actual.append(try await sut.readings(in: everything).execute())
            }
        }

        #expect(actual == expected)
        verify(dataKeys).dataKey().called(.once)
        verify(dataKeys).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
