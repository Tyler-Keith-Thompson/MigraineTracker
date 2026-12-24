import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Telemetry
@testable import TelemetryExport
import Testing

@Suite
struct TelemetryAttributeValueTests {
    @Test func onlyListedKeysAreKeptSortedByKeyTheLastValueOfAKeyWinning() {
        let pairs = [
            ("stage", "Requesting the weather"),
            ("latitude", "37.33"),
            ("error.case", "WeatherHistoryError.rejected"),
            ("kind", "migraine"),
            ("stage", "Filling the weather")
        ]
        let expected = [
            TelemetryAttributeValue(key: "error.case", value: "WeatherHistoryError.rejected"),
            TelemetryAttributeValue(key: "stage", value: "Filling the weather")
        ]

        let actual = TelemetryAttributeValue.allowed(pairs)

        #expect(actual == expected)
    }

    @Test func noPairsKeepNothing() {
        let actual = TelemetryAttributeValue.allowed([])

        #expect(actual.isEmpty)
    }

    // Against a naive reference: a dictionary of the listed keys' last values, sorted.
    @Test(.tags(.randomized))
    func whateverPairsAreGivenOnlyListedKeysAreKept() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let keys = TelemetryAttribute.allCases.map(\.rawValue) + ["latitude", "kind", "count", "Stage", "stage ", ""]
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let pairs = (0 ..< generator.integer(in: 0 ... 20)).map { index in
                (keys[generator.integer(in: 0 ... keys.count - 1)], "value \(index)")
            }
            let listed = Set(TelemetryAttribute.allCases.map(\.rawValue))
            var reference: [String: String] = [:]
            for (key, value) in pairs where listed.contains(key) {
                reference[key] = value
            }
            let expected = reference.sorted { $0.key < $1.key }.map { TelemetryAttributeValue(key: $0.key, value: $0.value) }

            let actual = TelemetryAttributeValue.allowed(pairs)

            #expect(actual == expected)
        }
    }
}
