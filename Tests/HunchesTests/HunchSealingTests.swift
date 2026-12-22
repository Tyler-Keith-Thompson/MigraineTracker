import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Generators
import Hunches
import MigraineLog
import MigraineTrackerTestSupport
import Mockable
import PropertyBased
import Sampling
import Testing

// What a sealed hunch shows and keeps: the same length whatever it holds, nothing of it in the
// clear, and everything back as it went in. The crypto is real; each store is in memory or in a
// directory of its own under the temporary directory, removed in a `defer`, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct HunchSealingTests {
    @Test func everyRecordSealsToOneLengthWhateverItHolds() async throws {
        let short = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let long = try Hunch(kinds: .only(PainKind.other(name: PainName(String(repeating: "x", count: 64))).category), conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4),
            HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11.1),
            HunchCondition(series: .relativeHumidity, measure: .sixHourChange, direction: .atOrAbove, threshold: 20)
        ])
        let removed = try Hunch(conditions: [HunchCondition(series: .usAirQualityIndex, measure: .level, direction: .atOrAbove, threshold: 101)])
        let expected = 1
        var actual: Set<Int> = []

        try await withTestContainer {
            Container.hunchStore.useProduction()
            let sut = Container.hunchStore()
            try await sut.keep(short).execute()
            try await sut.keep(long).execute()
            try await sut.keep(removed).execute()
            try await sut.remove(removed.id).execute()

            actual = Set(try await sut.unsyncedRecords(limit: 10).execute().map(\.sealed.count))
        }

        #expect(actual.count == expected)
    }

    @Test func noRecordHoldsTheNameOfTheKindItIsAboutInTheClear() async throws {
        let name = "Sinus pressure"
        let hunch = try Hunch(kinds: .only(PainKind.other(name: PainName(name)).category), conditions: [
            HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)
        ])
        var actual: [HunchRecord] = []

        try await withTestContainer {
            Container.hunchStore.useProduction()
            let sut = Container.hunchStore()
            try await sut.keep(hunch).execute()

            actual = try await sut.unsyncedRecords(limit: 10).execute()
        }

        #expect(actual.count == 1)
        #expect(actual.allSatisfy { $0.sealed.range(of: Data(name.utf8)) == nil && !$0.name.contains(name) })
    }

    @Test func eachRecordNamesItsKeyAndARandomName() async throws {
        let key = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(key)
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        var actual: [HunchRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(directory.appending(path: "Hunches.store"))
                try await sut.keep(hunch).execute()

                actual = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actual.map(\.keyIdentifier) == [key.identifier])
        #expect(actual.allSatisfy { UUID(uuidString: $0.name) != nil && $0.name != hunch.id.uuidString })
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func theRecordsLayoutIsTheFirst() {
        let expected = 1

        let actual = HunchRecord.layout

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message. Every field is
    // drawn: the identifier byte by byte, each kind, a name of 1 to 64 bytes, every series, measure
    // and direction, and thresholds over a wide range with some on whole numbers.
    @Test(.tags(.randomized))
    func everyHunchKeptInAFileIsReadBackUnchanged() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 50, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let series = HunchCondition.Series.allCases
            let measures = HunchCondition.Measure.allCases
            let directions = HunchCondition.Direction.allCases
            let hunches = (0 ..< generator.integer(in: 0 ... 4)).compactMap { _ -> Hunch? in
                let bytes = (0 ..< 16).map { _ in UInt8(generator.integer(in: 0 ... 255)) }
                let id = UUID(uuid: (
                    bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                    bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
                ))
                let nameLength = generator.integer(in: 1 ... 64)
                let name = String((0 ..< nameLength).map { _ in Character(UnicodeScalar(UInt8(generator.integer(in: 97 ... 122)))) })
                let kinds: [PainKindFilter] = [
                    .all,
                    .only(PainKind.migraine.category),
                    .only(PainKind.headache.category),
                    .only(PainKind.jointPain(nil).category),
                    .only(PainKind.backPain.category),
                    (try? PainName(name)).map { .only(PainKind.other(name: $0).category) } ?? .all
                ]
                let kind = kinds[generator.integer(in: 0 ... kinds.count - 1)]
                let conditions = (0 ..< generator.integer(in: 1 ... 3)).compactMap { _ -> HunchCondition? in
                    let measure = measures[generator.integer(in: 0 ... measures.count - 1)]
                    let size = generator.bernoulli(0.25) ? Double(generator.integer(in: 0 ... 1_100)) : generator.uniform(in: 0.0 ..< 1_100.0)
                    let threshold = measure == .level && generator.bernoulli(0.5) ? -size : size
                    return try? HunchCondition(
                        series: series[generator.integer(in: 0 ... series.count - 1)],
                        measure: measure,
                        direction: directions[generator.integer(in: 0 ... directions.count - 1)],
                        threshold: threshold
                    )
                }
                return try? Hunch(id: id, kinds: kind, conditions: conditions)
            }
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willReturn(DataKey())
            let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
            let url = directory.appending(path: "Hunches.store")
            // Kept in a file, then read by the store opened again, as a reference array holds them.
            let expected = hunches
            var actual: [Hunch]?
            defer { try? FileManager.default.removeItem(at: directory) }
            try? await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                for hunch in hunches {
                    try await Container.hunchFileStore(url).keep(hunch).execute()
                }
            }

            try? await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.hunchFileStore(url).hunches().execute()
            }

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
