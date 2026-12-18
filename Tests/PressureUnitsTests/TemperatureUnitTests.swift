import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import PressureUnits

@Suite
struct TemperatureUnitTests {
    @Test(arguments: [
        ("en_US", TemperatureUnit.fahrenheit), ("es_US", .fahrenheit), ("en_GB", .celsius), ("de_DE", .celsius), ("en_CA", .celsius),
        ("ja_JP", .celsius)
    ])
    func aRegionMeasuringInUSUnitsReadsFahrenheitAndEveryOtherCelsius(identifier: String, unit: TemperatureUnit) {
        let region = Locale(identifier: identifier)
        let expected = unit

        let actual = TemperatureUnit(region: region)

        #expect(actual == expected)
    }

    // The measurement system a person picks in Settings rides on the locale as its own component.
    @Test(arguments: [(Locale.MeasurementSystem.metric, TemperatureUnit.celsius), (.uk, .celsius), (.us, .fahrenheit)])
    func thePersonsOwnMeasurementSystemDecidesOverTheirRegions(system: Locale.MeasurementSystem, unit: TemperatureUnit) {
        var components = Locale.Components(identifier: system == .us ? "en_GB" : "en_US")
        components.measurementSystem = system
        let region = Locale(components: components)
        let expected = unit

        let actual = TemperatureUnit(region: region)

        #expect(actual == expected)
    }

    @Test func eachUnitIsFoundationsUnitOfTheSameName() {
        let expected = [UnitTemperature.fahrenheit, .celsius]

        let actual = TemperatureUnit.allCases.map(\.dimension)

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; the locale is drawn from it through SwiftPRNG's
    // platform-stable draws, so a failure replays from the seed in its message.
    @Test("Every locale's unit is Fahrenheit exactly when it measures in US units", .tags(.randomized))
    func everyLocalesUnitMatchesItsMeasurementSystem() async {
        let identifiers = Locale.availableIdentifiers.sorted()
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let region = Locale(identifier: identifiers[generator.integer(in: 0 ... identifiers.count - 1)])
            let expected: TemperatureUnit = region.measurementSystem == .us ? .fahrenheit : .celsius

            let actual = TemperatureUnit(region: region)

            #expect(actual == expected, "seed \(seed), locale \(region.identifier)")
        }
    }
}
