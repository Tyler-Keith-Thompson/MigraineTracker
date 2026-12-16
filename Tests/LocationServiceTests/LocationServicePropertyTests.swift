// Property tests against a naive reference: a point built as a whole number of hundredths of a
// degree plus less than half a hundredth comes back as those hundredths. Each test is
// self-contained; see LocationServiceLocationTests.swift for the hand-worked cases, ties included.

import Afluent
import DependencyInjection
import Generators
import LocationService
import MigraineTrackerTestSupport
import Mockable
import PropertyBased
import Sampling
import Testing

@Suite("LocationService: properties", .timeLimit(.minutes(1)))
struct LocationServicePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)` (not `.fixedSeed`, which replays swift-property-based's own
    // generator and changes between its releases). Draws are append-only: a new field draws last.
    @Test("Every location comes back as its nearest hundredths of a degree", .tags(.randomized))
    func locationsRoundToTheNearestHundredth() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let latitudeHundredths = generator.integer(in: -9_000 ... 9_000)
            let longitudeHundredths = generator.integer(in: -18_000 ... 18_000)
            // Kept short of a half, so the reference never meets a tie, where the multiplication's
            // rounding could tip the answer either way; ties are hand-worked cases.
            let latitudeOffset = generator.uniform(in: -0.49 ..< 0.49)
            let longitudeOffset = generator.uniform(in: -0.49 ..< 0.49)
            let location = Coordinate(
                latitude: (Double(latitudeHundredths) + latitudeOffset) / 100,
                longitude: (Double(longitudeHundredths) + longitudeOffset) / 100
            )
            let expected = Coordinate(
                latitude: Double(latitudeHundredths) / 100,
                longitude: Double(longitudeHundredths) / 100
            )

            try await withTestContainer {
                Container.locationService.useProduction()
                let manager = MockLocationManager()
                given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
                given(manager).requestLocation().willProduce {
                    AsyncStream { continuation in
                        continuation.yield(.success(location))
                        continuation.finish()
                    }
                }
                Container.locationServiceManager.register { manager }

                let sut = Container.locationService()
                let actual = try await sut.currentLocation().execute()

                #expect(actual == expected, "seed \(seed)")
            }
        }
    }
}
