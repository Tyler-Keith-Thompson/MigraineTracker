// Property tests against a naive reference: whatever samples the altimeter reports, the readings
// hold the same pressures and timestamps, in the same order. Each test is self-contained; see
// BarometerServiceTests.swift.

import BarometerService
import DependencyInjection
import Foundation
import Generators
import MigraineTrackerTestSupport
import Mockable
import PropertyBased
import Sampling
import Testing

@Suite("BarometerService: properties", .timeLimit(.minutes(1)))
struct BarometerServicePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)` (not `.fixedSeed`, which replays swift-property-based's own
    // generator and changes between its releases). Draws are append-only: a new field draws last.
    @Test("Every sample becomes the reading it holds, in order", .tags(.randomized))
    func samplesBecomeReadings() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 20)
            let samples = (0 ..< count).map { _ in
                AltimeterSample(
                    pressure: generator.uniform(in: 80 ..< 110),
                    timestamp: Date(timeIntervalSince1970: generator.uniform(in: 0 ..< 2_000_000_000))
                )
            }
            let expectedKilopascals = samples.map(\.pressure)
            let expectedTimestamps = samples.map(\.timestamp)
            let expectedSources = [PressureSource](repeating: .barometer, count: count)
            let expectedError = BarometerError.unavailable

            await withTestContainer {
                Container.barometerService.useProduction()
                let altimeter = MockAltimeter()
                let updates = MockAltimeterUpdates()
                given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
                given(altimeter).authorizationStatus.willReturn(.authorized)
                given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                    for sample in samples {
                        handler(.success(sample))
                    }
                    handler(.failure(.unavailable))
                    return updates
                }
                given(updates).stop().willReturn()
                Container.barometerAltimeter.register { altimeter }
                let deviceModel = MockDeviceModel()
                given(deviceModel).isIPad.willReturn(false)
                Container.barometerDeviceModel.register { deviceModel }

                let sut = Container.barometerService()
                var actual: [PressureReading] = []
                var actualError: BarometerError?
                do throws(BarometerError) {
                    for try await reading in sut.readings() {
                        actual.append(reading)
                    }
                } catch {
                    actualError = error
                }

                #expect(actual.map { $0.pressure.converted(to: .kilopascals).value } == expectedKilopascals, "seed \(seed)")
                #expect(actual.map(\.timestamp) == expectedTimestamps, "seed \(seed)")
                #expect(actual.map(\.source) == expectedSources, "seed \(seed)")
                #expect(actualError == expectedError, "seed \(seed)")
            }
        }
    }
}
