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
// keeps on its own, which waits until key sharing has looked for another device's key. The data key
// store is the real one, over a mocked Keychain that keeps its items in a KeychainItems
// (MigraineTrackerTestSupport). The test keeps its store in a directory of its own under the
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
}
