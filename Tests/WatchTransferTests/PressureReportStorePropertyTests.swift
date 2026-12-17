// A property test against a naive reference for the report kept for the complications: whatever
// reports the watch keeps, in the Keychain (a mock keeping its items in a KeychainItems) or in
// memory, the store reads back the last one, as the last element of the list of them would.
// Self-contained; see PressureReportStoreTests beside it.

import Afluent
import DependencyInjection
import Foundation
import Generators
import MigrainePrediction
import MigraineTrackerTestSupport
import Mockable
import PropertyBased
import Sampling
import Testing
import WatchTransfer

@Suite("WatchTransfer: the report kept for the complications", .timeLimit(.minutes(1)))
struct PressureReportStorePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Numbers are
    // drawn as any bits that make a finite number half the time, so the extremes travel too.
    @Test("The store reads back the last report kept", .tags(.randomized))
    func theStoreReadsBackTheLastReportKept() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func number() -> Double {
                while true {
                    let value = generator.bernoulli(0.5) ? Double(bitPattern: generator.next()) : generator.uniform(in: -1e10 ..< 1e10)
                    if value.isFinite { return value }
                }
            }
            let reports = (0 ..< generator.integer(in: 0 ... 5)).map { _ in
                PressureReport(
                    pressure: Measurement(value: number(), unit: .hectopascals),
                    timestamp: Date(timeIntervalSinceReferenceDate: number()),
                    threeHourChange: generator.bernoulli(0.5) ? Measurement(value: number(), unit: .hectopascals) : nil,
                    unit: generator.bernoulli(0.5) ? .hectopascals : .inchesOfMercury,
                    risk: generator.element(in: [RiskLevel?.none, .low, .moderate, .high]) ?? nil
                )
            }
            let inKeychain = generator.bernoulli(0.5)
            let expected = reports.last

            let actual = try? await withTestContainer {
                let items = KeychainItems()
                let keychain = MockSharedKeychain()
                given(keychain)
                    .data(account: .any).willProduce { account in items[account] }
                    .set(.any, account: .any).willProduce { data, account in items[account] = data }
                Container.watchTransferKeychain.register { keychain }
                Container.pressureReportStore.useProduction()
                Container.pressureReportKeychainStore.useProduction()
                let sut = inKeychain ? Container.pressureReportKeychainStore() : Container.pressureReportStore()
                for report in reports {
                    try await sut.keep(report).execute()
                }
                return try await sut.newest().execute()
            }

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
