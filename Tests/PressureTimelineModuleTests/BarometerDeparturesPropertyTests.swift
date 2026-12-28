// Property tests: any hours give the departures a naive reference gives. Each test is self-contained;
// see BarometerDeparturesTests.swift for hand-worked cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PressureUnits
import PropertyBased
import Sampling
import Testing
@testable import PressureTimelineModule

@Suite("PressureTimelineModule: barometer departures, properties", .timeLimit(.minutes(1)))
struct BarometerDeparturesPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through its
    // platform-stable draws, so a failure replays from the seed in its message. Draws are append-only.
    // Two weeks of hours, some of either source missing, with moves up and down that last hours, between
    // two places and two devices, some places unknown. Pressures in halves, so sums are exact.
    @Test("Any hours give the departures a naive reference gives", .tags(.randomized))
    func anyHoursMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = 1_797_379_200
            let places: [Coordinate?] = [
                Coordinate(latitude: 40.71, longitude: -74.01), Coordinate(latitude: 40.75, longitude: -74.01),
                Coordinate(latitude: 42.71, longitude: -74.01), nil
            ]
            let changes = generator.uniform(in: 0 ..< 0.1)
            let isRead = generator.uniform(in: 0.3 ..< 1)
            var (place, height, family) = (0, 0.0, DeviceFamily.iPhone)
            var hours: [Int: ReferenceHour] = [:]
            var weatherPlace = 0
            for hour in 0 ..< 336 {
                if generator.bernoulli(changes) { height = Double(generator.integer(in: -20 ... 20)) / 2 }
                if generator.bernoulli(changes / 4) { place = generator.integer(in: 0 ... 3) }
                if generator.bernoulli(changes / 4) { family = generator.bernoulli(0.5) ? .iPad : .iPhone }
                if generator.bernoulli(changes / 4) { weatherPlace = generator.integer(in: 0 ... 3) }
                let weather = Double(generator.integer(in: 1_980 ... 2_060)) / 2
                let hasWeather = generator.bernoulli(0.95)
                let hasBarometer = generator.bernoulli(isRead)
                hours[hour] = ReferenceHour(
                    weather: hasWeather ? weather : nil,
                    weatherPlace: places[weatherPlace],
                    barometer: hasBarometer ? weather - 40 + height : nil,
                    place: places[place],
                    family: family
                )
            }
            let entries = hours.sorted { $0.key < $1.key }.flatMap { hour, values -> [PressureHistoryEntry] in
                let time = Date(timeIntervalSince1970: Double(midnight + hour * 3_600))
                return [
                    values.weather.map { PressureReading(
                        pressure: Measurement(value: $0, unit: .hectopascals), timestamp: time, source: .weather, location: values.weatherPlace
                    ) },
                    values.barometer.map { PressureReading(
                        pressure: Measurement(value: $0, unit: .hectopascals), timestamp: time + 60, source: .barometer,
                        location: values.place, deviceFamily: values.family
                    ) }
                ].compactMap { $0.map(PressureHistoryEntry.reading) }
            }
            // The place the timeline gives an hour is the reading's own, or its device's nearest within
            // the hour, which the reference takes from the hours either side: the earlier of a tie.
            let located = hours.mapValues { $0 }.reduce(into: hours) { located, entry in
                guard entry.value.place == nil, entry.value.barometer != nil else { return }
                let near = [entry.key - 1, entry.key + 1].compactMap { hours[$0] }.first {
                    $0.barometer != nil && $0.place != nil && $0.family == entry.value.family
                }
                located[entry.key]?.place = near?.place
            }
            let expected = ReferenceHour.departures(of: located)

            let sut = BarometerDepartures(entries: entries)

            #expect(sut.hours.map { Int($0.time.timeIntervalSince1970) } == expected.map { midnight + $0.hour * 3_600 }, "seed \(seed)")
            #expect(sut.hours.map(\.departure) == expected.map(\.departure), "seed \(seed)")
            #expect(sut.hours.map(\.isLasting) == expected.map(\.isLasting), "seed \(seed)")
            #expect(sut.isNotable == !expected.allSatisfy { !$0.isLasting }, "seed \(seed)")
        }
    }
}

/// One hour's values, and the departures worked out from them the slow, obvious way: every hour looks
/// back and ahead over all the others.
private struct ReferenceHour {
    var weather: Double?
    var weatherPlace: Coordinate?
    var barometer: Double?
    var place: Coordinate?
    var family: DeviceFamily

    struct Departure {
        let hour: Int
        let stretch: Int
        let departure: Double
        let side: Int
        var isLasting = false
    }

    static func departures(of hours: [Int: ReferenceHour]) -> [Departure] {
        let stretches = stretches(of: hours)
        return lasting(departures(from: differences(of: hours, in: stretches), in: stretches))
    }

    /// Which stretch each barometer hour is in: a number per device, one more at each break.
    static func stretches(of hours: [Int: ReferenceHour]) -> [Int: Int] {
        var stretches: [Int: Int] = [:]
        for (number, family) in [DeviceFamily.iPhone, .iPad].enumerated() {
            var (stretch, previous) = (number * 1_000, Int?.none)
            for hour in 0 ..< 336 where hours[hour]?.barometer != nil && hours[hour]?.family == family {
                if let before = previous {
                    let (from, to) = (hours[before]?.place, hours[hour]?.place)
                    let apart = from.flatMap { from in to.map { from.distance(to: $0).value > 2_000 } }
                    if apart == true || (hour - before > 1 && apart == nil) { stretch += 1 }
                }
                stretches[hour] = stretch
                previous = hour
            }
        }
        return stretches
    }

    /// The barometer less the weather, at each hour both can be compared.
    static func differences(of hours: [Int: ReferenceHour], in stretches: [Int: Int]) -> [Int: Double] {
        var differences: [Int: Double] = [:]
        for (hour, _) in stretches {
            guard let values = hours[hour], let barometer = values.barometer, let weather = values.weather else { continue }
            if let place = values.place, let other = values.weatherPlace, place.distance(to: other).value > 25_000 { continue }
            differences[hour] = barometer - (weather + (hours[hour + 1]?.weather ?? weather)) / 2
        }
        return differences
    }

    /// The differences less the median of those around them.
    static func departures(from differences: [Int: Double], in stretches: [Int: Int]) -> [Departure] {
        var departures: [Departure] = []
        for hour in differences.keys.sorted() {
            let around = differences.filter { stretches[$0.key] == stretches[hour] && abs($0.key - hour) <= 84 }.map(\.value).sorted()
            guard around.count >= 8, let difference = differences[hour], let stretch = stretches[hour] else { continue }
            let half = around.count / 2
            let offset = around.count.isMultiple(of: 2) ? (around[half - 1] + around[half]) / 2 : around[half]
            let limit = 3 + 0.05 * abs(offset)
            let side = difference - offset >= limit ? 1 : difference - offset <= -limit ? -1 : 0
            departures.append(Departure(hour: hour, stretch: stretch, departure: difference - offset, side: side))
        }
        return departures
    }

    /// The departures, each marked when it is one of three in a row or more.
    static func lasting(_ unmarked: [Departure]) -> [Departure] {
        var departures = unmarked
        for index in departures.indices where departures[index].side != 0 {
            let this = departures[index]
            let family = departures.filter { $0.stretch == this.stretch }
            guard let position = family.firstIndex(where: { $0.hour == this.hour }) else { continue }
            var (first, last) = (position, position)
            while first > 0, family[first - 1].side == this.side, family[first].hour - family[first - 1].hour <= 6 { first -= 1 }
            while last + 1 < family.count, family[last + 1].side == this.side, family[last + 1].hour - family[last].hour <= 6 { last += 1 }
            departures[index].isLasting = last - first + 1 >= 3
        }
        return departures
    }
}
