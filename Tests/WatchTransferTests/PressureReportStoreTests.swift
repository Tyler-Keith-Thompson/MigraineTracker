import Afluent
import DependencyInjection
import Foundation
import MigrainePrediction
import MigraineTrackerTestSupport
import Mockable
import Testing
import WatchTransfer

// The report kept for the watch's complications, in memory and in the shared Keychain group. The
// Keychain store is real; only the Keychain is a mock. Where a test needs it to keep what it is
// given, the mock keeps its items in a KeychainItems (MigraineTrackerTestSupport), written by `set`
// and read by `data(account:)`.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportStoreTests {
    @Test func aStoreThatKeptNothingHoldsNoReport() async throws {
        try await withTestContainer {
            Container.pressureReportStore.useProduction()

            let sut = Container.pressureReportStore()
            let actual = try await sut.newest().execute()

            #expect(actual == nil)
        }
    }

    @Test func theNewestReportKeptReplacesTheOneBefore() async throws {
        try await withTestContainer {
            Container.pressureReportStore.useProduction()
            let first = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .low
            )
            let expected = PressureReport(
                pressure: Measurement(value: 1_012.5, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_350_400),
                threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
                unit: .inchesOfMercury,
                risk: .high
            )

            let sut = Container.pressureReportStore()
            try await sut.keep(first).execute()
            try await sut.keep(expected).execute()
            let actual = try await sut.newest().execute()

            #expect(actual == expected)
        }
    }

    @Test func theKeychainStoreReplacesTheReportKeptBefore() async throws {
        try await withTestContainer {
            let items = KeychainItems()
            let keychain = MockSharedKeychain()
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .set(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.watchTransferKeychain.register { keychain }
            Container.pressureReportKeychainStore.useProduction()
            let first = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .low
            )
            let expected = PressureReport(
                pressure: Measurement(value: 1_012.5, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_350_400),
                threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
                unit: .inchesOfMercury,
                risk: .high
            )

            let sut = Container.pressureReportKeychainStore()
            try await sut.keep(first).execute()
            try await sut.keep(expected).execute()
            let actual = try await sut.newest().execute()

            #expect(actual == expected)
        }
    }

    @Test func aReportKeptInTheKeychainReadsBackFromAnotherStoreOverIt() async throws {
        let items = KeychainItems()
        let expected = PressureReport(
            pressure: Measurement(value: 1_012.5, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_350_400),
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .inchesOfMercury,
            risk: .moderate
        )
        try await withTestContainer {
            let keychain = MockSharedKeychain()
            given(keychain).set(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.watchTransferKeychain.register { keychain }
            Container.pressureReportKeychainStore.useProduction()
            try await Container.pressureReportKeychainStore().keep(expected).execute()
        }

        try await withTestContainer {
            let keychain = MockSharedKeychain()
            given(keychain).data(account: .any).willProduce { account in items[account] }
            Container.watchTransferKeychain.register { keychain }
            Container.pressureReportKeychainStore.useProduction()

            let sut = Container.pressureReportKeychainStore()
            let actual = try await sut.newest().execute()

            #expect(actual == expected)
        }
    }

    @Test func theReportIsKeptUnderOneAccount() async throws {
        try await withTestContainer {
            let items = KeychainItems()
            let keychain = MockSharedKeychain()
            given(keychain).set(.any, account: .any).willProduce { data, account in items[account] = data }
            Container.watchTransferKeychain.register { keychain }
            Container.pressureReportKeychainStore.useProduction()
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let expected = ["pressureReport"]

            let sut = Container.pressureReportKeychainStore()
            try await sut.keep(report).execute()
            let actual = items.accounts

            #expect(actual == expected)
        }
    }

    @Test func aKeychainWithoutTheItemHoldsNoReport() async throws {
        try await withTestContainer {
            let keychain = MockSharedKeychain()
            given(keychain).data(account: .any).willReturn(nil)
            Container.watchTransferKeychain.register { keychain }
            Container.pressureReportKeychainStore.useProduction()

            let sut = Container.pressureReportKeychainStore()
            let actual = try await sut.newest().execute()

            #expect(actual == nil)
        }
    }

    @Test(arguments: [SharedKeychainError.interactionNotAllowed, .missingEntitlement, .failure])
    func aKeychainThatCantBeReadThrowsCannotRead(_ error: SharedKeychainError) async {
        await withTestContainer {
            let keychain = MockSharedKeychain()
            given(keychain).data(account: .any).willThrow(error)
            Container.watchTransferKeychain.register { keychain }
            Container.pressureReportKeychainStore.useProduction()
            let expected = PressureReportStoreError.cannotRead

            let sut = Container.pressureReportKeychainStore()

            await #expect(throws: expected) { try await sut.newest().execute() }
        }
    }

    @Test(arguments: [SharedKeychainError.interactionNotAllowed, .missingEntitlement, .failure])
    func aKeychainThatCantBeWrittenThrowsCannotSave(_ error: SharedKeychainError) async {
        await withTestContainer {
            let keychain = MockSharedKeychain()
            given(keychain).set(.any, account: .any).willThrow(error)
            Container.watchTransferKeychain.register { keychain }
            Container.pressureReportKeychainStore.useProduction()
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let expected = PressureReportStoreError.cannotSave

            let sut = Container.pressureReportKeychainStore()

            await #expect(throws: expected) { try await sut.keep(report).execute() }
        }
    }

    @Test func aReportThatCantBeWrittenLeavesTheOneBefore() async throws {
        try await withTestContainer {
            let items = KeychainItems()
            let keychain = MockSharedKeychain()
            let expected = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .low
            )
            let later = PressureReport(
                pressure: Measurement(value: 1_012.5, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_350_400),
                threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
                unit: .hectopascals,
                risk: .high
            )
            // The first write is kept; any after it is refused, as before the device's first unlock.
            given(keychain)
                .data(account: .any).willProduce { account in items[account] }
                .set(.any, account: .any).willProduce { data, account in
                    guard items[account] == nil else { throw SharedKeychainError.interactionNotAllowed }
                    items[account] = data
                }
            Container.watchTransferKeychain.register { keychain }
            Container.pressureReportKeychainStore.useProduction()
            let sut = Container.pressureReportKeychainStore()
            try await sut.keep(expected).execute()

            _ = try? await sut.keep(later).execute()
            let actual = try await sut.newest().execute()

            #expect(actual == expected)
        }
    }

    @Test func anItemThatHoldsNoPropertyListThrowsCannotRead() async {
        await withTestContainer {
            let keychain = MockSharedKeychain()
            given(keychain).data(account: .any).willReturn(Data("not a property list".utf8))
            Container.watchTransferKeychain.register { keychain }
            Container.pressureReportKeychainStore.useProduction()
            let expected = PressureReportStoreError.cannotRead

            let sut = Container.pressureReportKeychainStore()

            await #expect(throws: expected) { try await sut.newest().execute() }
        }
    }

    @Test func aPropertyListWithoutAPressureThrowsCannotRead() async throws {
        let context: [String: Data] = ["unit": Data("hectopascals".utf8)]
        let bytes = try PropertyListEncoder().encode(context)
        await withTestContainer {
            let keychain = MockSharedKeychain()
            given(keychain).data(account: .any).willReturn(bytes)
            Container.watchTransferKeychain.register { keychain }
            Container.pressureReportKeychainStore.useProduction()
            let expected = PressureReportStoreError.cannotRead

            let sut = Container.pressureReportKeychainStore()

            await #expect(throws: expected) { try await sut.newest().execute() }
        }
    }
}
