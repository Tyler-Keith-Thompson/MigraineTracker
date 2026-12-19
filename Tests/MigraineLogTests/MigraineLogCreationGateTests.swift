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
// does, so the one-tap log never fails waiting on another device. The data key store is the real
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

    @Test func readingANewLogWhileTheGateIsHeldMakesNoKeyAndThrowsDataKeyUnavailable() async throws {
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
                    _ = try await Container.migraineLogFileStore(url)
                        .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                        .execute()
                }
            }
        }

        #expect(actual == expected)
        #expect(items["dataKey"] == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
