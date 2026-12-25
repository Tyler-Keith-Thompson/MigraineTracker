import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import MigraineTrackerTestSupport
import Mockable
import Testing

// While the app hasn't learned whether another of the person's devices shares a data key, the
// creation gate is held and nothing the app keeps on its own makes a key; a migraine the person logs
// does, so the one-tap log never fails waiting on another device. A log that holds nothing, read or
// changed meanwhile, answers as an empty log without a key. The data key store is the real
// one, over a mocked Keychain that keeps its items in a KeychainItems (MigraineTrackerTestSupport).
// Each test keeps its store in a directory of its own under the temporary directory, removed in a
// `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogCreationGateTests {
    @Test func aMigraineLoggedWhileTheGateIsHeldMakesThisDevicesKeyAndIsKept() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expected = [entry]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            actual = try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                return try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(items["dataKey"] != nil)
        #expect(gate.isHeld)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func readingANewLogWhileTheGateIsHeldGivesNoEntriesAndMakesNoKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expected: [MigraineEntry] = []
        var actual: [MigraineEntry] = [MigraineEntry(start: Date(timeIntervalSince1970: 1))]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            actual = try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                return try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        #expect(items["dataKey"] == nil)
        verify(keychain).add(.any, account: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Every call but keeping an entry or another device's records answers as an empty log does.
    @Test func everyCallButKeepingOnANewLogWhileTheGateIsHeldAnswersAsAnEmptyLogAndMakesNoKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expectedErrors: [MigraineLogError?] = [.entryNotFound, .entryNotFound, .entryNotFound, .entryNotFound]
        let expectedRecords: [MigraineLogRecord] = []
        var actualErrors: [MigraineLogError?] = []
        var actualRecords: [MigraineLogRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                let sut = Container.migraineLogFileStore(url)
                do {
                    try await sut.remove(entry).execute()
                } catch {
                    actualErrors.append(error as? MigraineLogError)
                }
                do {
                    try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()
                } catch {
                    actualErrors.append(error as? MigraineLogError)
                }
                do {
                    try await sut.updateStart(of: entry, to: Date(timeIntervalSince1970: 7_200)).execute()
                } catch {
                    actualErrors.append(error as? MigraineLogError)
                }
                do {
                    try await sut.updateKind(of: entry, to: .headache).execute()
                } catch {
                    actualErrors.append(error as? MigraineLogError)
                }
                try await sut.removeAll().execute()
                try await sut.markAllUnsynced().execute()
                try await sut.markSynced([]).execute()
                actualRecords = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actualErrors == expectedErrors)
        #expect(actualRecords == expectedRecords)
        #expect(items["dataKey"] == nil)
        verify(keychain).add(.any, account: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Records from another device open the store as a write does: they come only under a key this
    // device holds, so with none held the store waits on the gate rather than making one.
    @Test func receivingOnANewLogWhileTheGateIsHeldMakesNoKeyAndThrowsDataKeyUnavailable() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expected = MigraineLogError.dataKeyUnavailable
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            actual = await #expect(throws: MigraineLogError.self) {
                try await withTestContainer {
                    Container.envelopeEncryptionKeychain.register { keychain }
                    Container.dataKeyCreationGate.register { gate }
                    Container.dataKeyStore.useProduction()
                    Container.migraineLogFileStore.useProduction()
                    try await Container.migraineLogFileStore(url).receive([]).execute()
                }
            }
        }

        #expect(actual == expected)
        #expect(items["dataKey"] == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The empty read keeps nothing open, so the log opens under the key the migraine makes.
    @Test func aMigraineLoggedAfterAnEmptyReadWhileTheGateIsHeldIsKeptAndReadBack() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expectedBefore: [MigraineEntry] = []
        let expectedAfter = [entry]
        var actualBefore: [MigraineEntry] = [entry]
        var actualAfter: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                let sut = Container.migraineLogFileStore(url)
                let everything = DateInterval(start: .distantPast, end: .distantFuture)
                actualBefore = try await sut.entries(in: everything).execute()
                try await sut.append(entry).execute()
                actualAfter = try await sut.entries(in: everything).execute()
            }
        }

        #expect(actualBefore == expectedBefore)
        #expect(actualAfter == expectedAfter)
        #expect(items["dataKey"] != nil)
        #expect(gate.isHeld)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Opened under the key held, the store is kept open: the second read asks for the key no more.
    // A mocked data key store here, which counts the reads.
    @Test func aNewLogReadWhileAKeyIsHeldOpensOnceUnderIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(DataKey())
            .makeDataKey(for: .any).willReturn(DataKey())
        let expected: [[MigraineEntry]] = [[], []]
        var actual: [[MigraineEntry]] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.dataKeyStore.register { dataKeys }
                Container.migraineLogFileStore.useProduction()
                let sut = Container.migraineLogFileStore(url)
                let everything = DateInterval(start: .distantPast, end: .distantFuture)
                actual.append(try await sut.entries(in: everything).execute())
                actual.append(try await sut.entries(in: everything).execute())
            }
        }

        #expect(actual == expected)
        verify(dataKeys).dataKey().called(.once)
        verify(dataKeys).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
