import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

// Places by hand: a degree of latitude is 111.195 km on a sphere of 6371.0088 km, so 0.01° is
// 1.112 km and 2 km north of 39.74 is 39.74 + 2/111.195. The same-place rule is 2 km, inclusive.
@Suite
struct SamePlaceTests {
    @Test(arguments: [
        (kilometers: 0.0, expected: true),
        (1.0, true),
        (1.999, true),
        (2.001, false),
        (50.0, false)
    ])
    func twoPointsAreOnePlaceWithinTwoKilometers(kilometers: Double, expected: Bool) {
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let other = Coordinate(latitude: 39.74 + kilometers / 111.194_93, longitude: -104.99)

        let actual = home.isSamePlace(as: other)

        #expect(actual == expected)
    }

    @Test func aDegreeOfLatitudeIsItsArcOnTheMeanSphere() {
        let expected = 111_195.08
        let first = Coordinate(latitude: 0, longitude: 0)
        let second = Coordinate(latitude: 1, longitude: 0)

        let actual = first.distance(to: second).converted(to: .meters).value

        #expect(abs(actual - expected) < 0.1)
    }

    // A degree of longitude at 60° is half the equator's: 55.597 km.
    @Test func aDegreeOfLongitudeShrinksWithTheCosineOfTheLatitude() {
        let expected = 55_597.54
        let first = Coordinate(latitude: 60, longitude: 0)
        let second = Coordinate(latitude: 60, longitude: 1)

        let actual = first.distance(to: second).converted(to: .meters).value

        #expect(abs(actual - expected) < 1)
    }

    @Test func degreesThatAreNotNumbersAreNoPlace() {
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let damaged = Coordinate(latitude: .nan, longitude: -104.99)

        #expect(!home.isSamePlace(as: damaged))
        #expect(!damaged.isSamePlace(as: damaged))
    }

    // An unknown place can't show a move, so it is the same as any other; only two known places
    // more than 2 km apart differ.
    @Test(arguments: [
        (Coordinate?.none, Coordinate?.none, true),
        (Coordinate(latitude: 39.74, longitude: -104.99), nil, true),
        (nil, Coordinate(latitude: 39.74, longitude: -104.99), true),
        (Coordinate(latitude: 39.74, longitude: -104.99), Coordinate(latitude: 39.75, longitude: -104.98), true),
        (Coordinate(latitude: 39.74, longitude: -104.99), Coordinate(latitude: 40.19, longitude: -104.99), false)
    ])
    func placesDifferOnlyWhenBothAreKnownAndApart(first: Coordinate?, second: Coordinate?, expected: Bool) {
        let actual = Coordinate.areSamePlace(first, second)

        #expect(actual == expected)
    }

    // Fixes at 0 s (home) and 7200 s (away): a moment takes the nearer within an hour, the earlier
    // of a tie, and none past an hour from both.
    @Test(arguments: [
        (seconds: 0.0, expected: Optional(Coordinate(latitude: 1, longitude: 1))),
        (3_600, Coordinate(latitude: 1, longitude: 1)),
        (3_601, Coordinate(latitude: 2, longitude: 2)),
        (5_000, Coordinate(latitude: 2, longitude: 2)),
        (10_800, Coordinate(latitude: 2, longitude: 2)),
        (10_801, nil),
        (-3_600, Coordinate(latitude: 1, longitude: 1)),
        (-3_601, nil),
        (.nan, nil)
    ])
    func aMomentTakesTheNearestFixWithinAnHour(seconds: Double, expected: Coordinate?) {
        let sut = LocationFixes([
            (Date(timeIntervalSince1970: 7_200), Coordinate(latitude: 2, longitude: 2)),
            (Date(timeIntervalSince1970: 0), Coordinate(latitude: 1, longitude: 1))
        ])

        let actual = sut.nearest(to: Date(timeIntervalSince1970: seconds))

        #expect(actual == expected)
    }

    @Test func noFixesPlaceNothing() {
        let sut = LocationFixes([])

        let actual = sut.nearest(to: Date(timeIntervalSince1970: 0))

        #expect(actual == nil)
    }

    // A reading without a location takes its own family's nearest fix, never another's, and a
    // weather reading keeps its own.
    @Test func aReadingWithoutALocationTakesItsOwnFamilysNearestFix() {
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let away = Coordinate(latitude: 40.19, longitude: -104.99)
        func reading(_ seconds: Double, _ location: Coordinate?, _ family: DeviceFamily?, source: PressureSource = .barometer) -> PressureReading {
            PressureReading(
                pressure: Measurement(value: 100, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: seconds),
                source: source,
                location: location,
                deviceFamily: family
            )
        }
        let readings = [
            reading(0, home, .iPhone),
            reading(60, away, .iPad),
            reading(120, nil, .iPhone),
            reading(180, nil, .iPad),
            reading(5_000, nil, .iPhone),
            reading(240, nil, nil, source: .weather)
        ]
        let expected: [Coordinate?] = [home, away, home, away, nil, nil]

        let actual = readings.places()

        #expect(actual == expected)
    }

    // Two of the iPhone's readings at the same moment, at two places: each keeps its own location
    // rather than the fix the other's tie would give it.
    @Test func aReadingWithALocationKeepsItsOwnEvenWhenAnotherTiesWithIt() {
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let away = Coordinate(latitude: 40.19, longitude: -104.99)
        let readings = [home, away].map { location in
            PressureReading(
                pressure: Measurement(value: 100, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 0),
                source: .barometer,
                location: location,
                deviceFamily: .iPhone
            )
        }
        let expected: [Coordinate?] = [home, away]

        let actual = readings.places()

        #expect(actual == expected)
    }

    // A naive reference: for random fixes and moments, the nearest fix by a full scan within the
    // hour, the earlier of a tie.
    @Test("The nearest fix matches a naive scan", .tags(.randomized))
    func nearestMatchesANaiveScan() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            // Distinct times, so no two fixes tie at one moment.
            let times = generator.shuffled(Array(0 ... 20)).prefix(generator.integer(in: 0 ... 8))
            let fixes = times.enumerated().map { index, time in
                (Date(timeIntervalSince1970: Double(time * 600)), Coordinate(latitude: Double(index), longitude: 0))
            }
            let moment = Date(timeIntervalSince1970: Double(generator.integer(in: -3_600 ... 15_600)))
            let candidates = fixes.filter { abs($0.0.timeIntervalSince(moment)) <= 3_600 }
            let nearestGap = candidates.map { abs($0.0.timeIntervalSince(moment)) }.min()
            let expected = candidates
                .filter { abs($0.0.timeIntervalSince(moment)) == nearestGap }
                .min { $0.0 < $1.0 }?.1

            let actual = LocationFixes(fixes).nearest(to: moment)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
