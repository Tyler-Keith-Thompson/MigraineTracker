import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import MigraineTrackerTestSupport
import Mockable
import Testing
import WatchTransfer

// What was logged lately, kept for the Smart Stack's log button in memory and in the shared Keychain group.
// The Keychain store is real; only the Keychain is a mock.
@Suite(.timeLimit(.minutes(1)))
struct RecentLogStoreTests {
    @Test func aStoreInMemoryHoldsNothingThenTheRecordKeptLast() async throws {
        try await withTestContainer {
            Container.recentLogStore.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_346_800)
            let expected = RecentLog(entries: [MigraineEntry(start: start, kind: .headache)])

            let empty = try await Container.recentLogStore().newest().execute()
            try await Container.recentLogStore().keep(RecentLog(unsaved: MigraineEntry(start: start))).execute()
            try await Container.recentLogStore().keep(expected).execute()
            let actual = try await Container.recentLogStore().newest().execute()

            #expect(empty == RecentLog())
            #expect(actual == expected)
        }
    }

    // The app keeps it and the widget extension reads it, each with a store of its own.
    @Test func aRecordKeptInTheKeychainReadsBackFromAnotherStoreOverIt() async throws {
        try await withTestContainer {
            let items = KeychainItems()
            let keychain = MockSharedKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .set(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.watchTransferKeychain.register { keychain }
            Container.recentLogKeychainStore.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_346_800.25)
            let expected = RecentLog(
                entries: [
                    MigraineEntry(start: start, kind: .jointPain(.knees)),
                    MigraineEntry(start: start, kind: .other(name: try PainName("Sinus pain")))
                ],
                unsaved: MigraineEntry(start: start, kind: .headache)
            )
            let expectedAccounts = ["recentLog"]

            try await Container.recentLogKeychainStore().keep(RecentLog()).execute()
            try await Container.recentLogKeychainStore().keep(expected).execute()
            let actual = try await Container.recentLogKeychainStore().newest().execute()

            #expect(actual == expected)
            #expect(items.accounts == expectedAccounts)
        }
    }

    @Test func aKeychainWithoutTheItemHoldsAnEmptyRecord() async throws {
        try await withTestContainer {
            let keychain = MockSharedKeychain()
            given(keychain).data(account: .any).willReturn(nil)
            Container.watchTransferKeychain.register { keychain }
            Container.recentLogKeychainStore.useProduction()
            let expected = RecentLog()

            let actual = try await Container.recentLogKeychainStore().newest().execute()

            #expect(actual == expected)
        }
    }

    @Test(arguments: [SharedKeychainError.interactionNotAllowed, .missingEntitlement, .failure])
    func aKeychainThatRefusesThrowsCannotReadAndCannotSave(_ error: SharedKeychainError) async {
        await withTestContainer {
            let keychain = MockSharedKeychain()
            given(keychain)
                .data(account: .any).willThrow(error)
                .set(.any, account: .any).willThrow(error)
            Container.watchTransferKeychain.register { keychain }
            Container.recentLogKeychainStore.useProduction()

            let sut = Container.recentLogKeychainStore()

            await #expect(throws: RecentLogStoreError.cannotRead) { try await sut.newest().execute() }
            await #expect(throws: RecentLogStoreError.cannotSave) { try await sut.keep(RecentLog()).execute() }
        }
    }

    @Test func anItemThatHoldsNoRecordThrowsCannotRead() async throws {
        let entryWithoutAStart: [String: [[String: Data]]] = ["entries": [["id": Data(repeating: 1, count: 16)]]]
        let malformed = [Data("not a property list".utf8), try PropertyListEncoder().encode(entryWithoutAStart)]
        for bytes in malformed {
            await withTestContainer {
                let keychain = MockSharedKeychain()
                given(keychain).data(account: .any).willReturn(bytes)
                Container.watchTransferKeychain.register { keychain }
                Container.recentLogKeychainStore.useProduction()

                let sut = Container.recentLogKeychainStore()

                await #expect(throws: RecentLogStoreError.cannotRead) { try await sut.newest().execute() }
            }
        }
    }
}
