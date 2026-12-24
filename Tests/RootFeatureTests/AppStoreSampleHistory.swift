import BarometerService
import Foundation
import SeedTrees

// The App Store screenshots' history, made for them rather than added to SampleData: only these
// images read it, and its story is shaped to what they show (Patterns found, the forecast matching
// the migraine days). Rejected: four SampleWeeks back to back, whose migraines come a week apart, so
// every one fell on another's matched weeks and Insights could compare none of them.
//
// Sixteen weeks of hourly weather ending at the screenshots' now, with fronts of fixed time and
// shape and only the noise, each front's depth and length and the migraines' minutes drawn from the
// seed. Thirteen fronts bring a migraine about 13 hours into their fall; three pass with none, and
// one migraine comes with no front. The migraines' hours were picked so that no one of them falls
// within a day and a quarter of another's hour one to four weeks either side, so each keeps the
// matched weeks the case-crossover compares it with, and the latest is over two weeks old, so none
// waits for its week after and Insights leads with its Patterns rather than an early look whose
// certainty is always too early to tell. A last front started 13 hours before now and
// goes on in the forecast, at the same point of its fall as the migraines were, so Home's match finds
// the forecast looking like the migraine days.
/// A synthetic history of pressure, temperature, humidity and air quality with migraines, for the
/// App Store screenshots.
struct AppStoreSampleHistory {
    /// The weather source's readings, one at each whole hour up to the hour of `now`, oldest first.
    let weather: [PressureReading]
    /// The forecast's readings, one at each whole hour from the hour of `now` through seven days.
    let forecast: [PressureReading]
    /// The barometer's readings, one at each whole minute of the three hours up to `now`.
    let barometer: [PressureReading]
    /// When each migraine started, earliest first.
    let migraineStarts: [Date]

    /// The history of the 16 weeks of whole hours up to `now`, drawn from `seed`.
    init(endingAt now: Date, seed: UInt64) {
        let seeds = SeedTree(seed)
        let start = Self.wholeHour(of: now).addingTimeInterval(-Double(Self.hours - 1) * Self.secondsPerHour)
        let past = Self.frontStartHours.enumerated().map { index, hour in
            Front(
                start: Double(hour),
                depth: seeds["front depth", index].uniform(in: 9.5 ..< 13),
                fall: seeds["front fall", index].uniform(in: 16 ..< 20)
            )
        }
        // The front under way now deep and long, so the forecast's day ahead still falls.
        let fronts = past + [Front(start: Double(Self.hours - 1 - Self.hoursIntoFall), depth: 13, fall: 20)]
        func reading(atHour hour: Int, source: PressureSource) -> PressureReading {
            let time = Double(hour)
            let weather = Weather(hour: time, of: Self.hours, fronts: fronts)
            return PressureReading(
                pressure: Measurement(value: weather.pressure + seeds["pressure", hour].uniform(in: -0.2 ..< 0.2), unit: .hectopascals),
                timestamp: start.addingTimeInterval(time * Self.secondsPerHour),
                source: source,
                location: Self.place,
                conditions: WeatherConditions(
                    temperature: Measurement(value: weather.temperature + seeds["temperature", hour].uniform(in: -0.4 ..< 0.4), unit: .celsius),
                    relativeHumidity: min(100, max(15, weather.humidity + seeds["humidity", hour].uniform(in: -2 ..< 2)))
                ),
                airQuality: AirQuality(usAirQualityIndex: (weather.airQualityIndex + seeds["air", hour].uniform(in: -3 ..< 3)).rounded())
            )
        }
        weather = (0 ..< Self.hours).map { reading(atHour: $0, source: .weather) }
        forecast = (Self.hours - 1 ..< Self.hours + Self.forecastHours).map { reading(atHour: $0, source: .forecast) }
        let lastMinute = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60)
        barometer = (0 ..< Self.barometerMinutes).map { minute in
            let timestamp = lastMinute.addingTimeInterval(-Double(Self.barometerMinutes - 1 - minute) * 60)
            let hour = timestamp.timeIntervalSince(start) / Self.secondsPerHour
            let level = Weather(hour: hour, of: Self.hours, fronts: fronts).pressure - Self.altitudeOffset
            return PressureReading(
                pressure: Measurement(value: level + seeds["barometer", minute].uniform(in: -0.05 ..< 0.05), unit: .hectopascals),
                timestamp: timestamp,
                source: .barometer
            )
        }
        migraineStarts = Self.migraineHours.enumerated().map { index, hour in
            let minutes = seeds["migraine", index].integer(in: -60 ..< 60)
            return start.addingTimeInterval(Double(hour) * Self.secondsPerHour + Double(minutes) * 60)
        }
    }
}

extension AppStoreSampleHistory {
    /// The hours of history: 16 weeks.
    static let hours = 16 * 168
    /// The forecast's hours after the hour of now: seven days.
    static let forecastHours = 7 * 24
    /// The barometer's minutes up to now: three hours.
    static let barometerMinutes = 180
    /// How much lower the barometer reads than the sea-level pressure, in hectopascals.
    static let altitudeOffset = 12.0
    /// The hours into a front's fall a migraine starts at.
    static let hoursIntoFall = 13
    /// The hour each migraine starts in, counted from the history's first.
    static let migraineHours = [73, 171, 372, 475, 609, 910, 1_012, 1_213, 1_317, 1_447, 1_748, 2_025, 2_152, 2_286]
    /// The migraine that came with no front.
    static let migraineWithoutFront = 1_447
    /// The fronts that brought no migraine, by the hour each starts at.
    static let frontsWithoutMigraine = [760, 1_600, 2_420]
    /// The hour every front before now's starts at: one before each migraine but one, and those that
    /// brought none.
    static let frontStartHours = (migraineHours.filter { $0 != migraineWithoutFront }.map { $0 - hoursIntoFall } + frontsWithoutMigraine).sorted()
    /// Downtown Chicago, a public place rather than anyone's.
    static let place = Coordinate(latitude: 41.88, longitude: -87.63)
    static let secondsPerHour = 3_600.0

    static func wholeHour(of date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / secondsPerHour).rounded(.down) * secondsPerHour)
    }
}

/// A cold front: the pressure falls `depth` over `fall` hours, stays low six, and comes back over a
/// day and a quarter; the humidity rises through the fall and the temperature drops at its end.
private struct Front {
    let start: Double
    let depth: Double
    let fall: Double

    /// How far the front has moved the pressure, in hectopascals, `hour` hours from the first.
    func pressure(atHour hour: Double) -> Double {
        let since = hour - start
        let low = fall + 6
        let recovery = 30.0
        switch since {
        case ..<0: return 0
        case ..<fall: return -depth * smoothstep(since / fall)
        case ..<low: return -depth
        case ..<(low + recovery): return -depth * (1 - smoothstep((since - low) / recovery))
        default: return 0
        }
    }

    /// How far the front has moved the temperature, in degrees Celsius: down 7 over the last six
    /// hours of the fall, back over two days after the low.
    func temperature(atHour hour: Double) -> Double {
        let since = hour - start
        let drop = 7.0
        if since < fall - 6 { return 0 }
        if since < fall { return -drop * smoothstep((since - fall + 6) / 6) }
        if since < fall + 6 { return -drop }
        return -drop * (1 - smoothstep(min(1, (since - fall - 6) / 48)))
    }

    /// How far the front has moved the relative humidity, in percentage points: up 22 from six hours
    /// into the fall to its end, back over a day after the low.
    func humidity(atHour hour: Double) -> Double {
        let since = hour - start
        let rise = 22.0
        if since < 6 { return 0 }
        if since < fall { return rise * smoothstep((since - 6) / (fall - 6)) }
        if since < fall + 6 { return rise }
        return rise * (1 - smoothstep(min(1, (since - fall - 6) / 24)))
    }

    private func smoothstep(_ value: Double) -> Double {
        let clamped = min(1, max(0, value))
        return clamped * clamped * (3 - 2 * clamped)
    }
}

/// The weather at one hour: slow waves of high and low pressure, the atmospheric tide, the season's
/// cooling from late summer into December, the day's warmth, and the fronts.
private struct Weather {
    let pressure: Double
    let temperature: Double
    let humidity: Double
    let airQualityIndex: Double

    // Under 6 hPa a day of change from the waves and the tide together, so only a front passes
    // the falls Insights counts.
    init(hour: Double, of hours: Int, fronts: [Front]) {
        let waves = 2.5 * sin(2 * .pi * hour / 156) + 1.2 * sin(2 * .pi * hour / 79 + 1)
        let tide = 0.8 * sin(2 * .pi * hour / 12)
        pressure = 1_016 + waves + tide + fronts.map { $0.pressure(atHour: hour) }.reduce(0, +)
        // The day warmest at 21:00 UTC, 3 PM in Chicago.
        let day = cos(2 * .pi * (hour.truncatingRemainder(dividingBy: 24) - 21) / 24)
        let season = 24 - 25 * hour / Double(hours)
        // Waves of warmer and cooler, damper and drier days, so a day's temperature and humidity vary
        // as the pressure does, and a front's fall stands out from the ordinary days more than its
        // humidity does.
        let temperatureWaves = 4 * sin(2 * .pi * hour / 103 + 2)
        let humidityWaves = 12 * sin(2 * .pi * hour / 65 + 0.5)
        temperature = season + 4.5 * day + temperatureWaves + fronts.map { $0.temperature(atHour: hour) }.reduce(0, +)
        humidity = 68 - 12 * day + humidityWaves + fronts.map { $0.humidity(atHour: hour) }.reduce(0, +)
        airQualityIndex = 38 + 10 * day + 6 * sin(2 * .pi * hour / 101)
    }
}
