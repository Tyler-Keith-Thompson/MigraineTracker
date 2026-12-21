import BarometerService
import Foundation
import WeatherHistory

// Its own gaps rather than the weather's: an hour is held for the weather once it has its
// conditions, whatever the air, so a failing air quality source never sends the weather back for
// hours it already has. Rejected: counting an hour as held only with both, which made every fill
// ask both sources for 90 days and store the weather of each hour again while the air failed; and
// asking the air only with the weather's own requests, which would leave the hours stored while the
// air failed without it for good.
/// The hours a fill asks the air quality source about, and the requests that ask for them: the
/// hours it asks the weather source for, the hours it holds the weather's conditions of but no air
/// quality, and, while the last two days hold no air quality at all, every hour of the 90 days
/// before them, which it has not read.
///
/// No hour is older than `_WeatherFill.firstSpan` before now, as the source holds the last 92 days
/// alone, so one request asks for them all.
struct AirQualityGaps {
    /// The requests, oldest first: from the start of each one's first hour to the end of its last.
    let requests: [DateInterval]

    /// The air quality gaps of a fill up to `now`.
    ///
    /// - Parameters:
    ///   - now: The time the fill fills up to.
    ///   - weatherGaps: The hours the fill asks the weather source for.
    ///   - held: The weather readings with conditions the fill read from the history.
    ///   - unread: Hours to ask about that the fill hasn't read the history of, or `nil` for none.
    /// - Complexity: O(*h* + *n*) for *h* hours in the 90 days and *n* readings held.
    init(now: Date, weatherGaps: WeatherGaps, held: [PressureReading], unread: DateInterval?) {
        let window = DateInterval(start: now.addingTimeInterval(-_WeatherFill.firstSpan), end: now)
        let lacking = held.hoursLackingAirQuality
        func wanted(_ hour: Int) -> Bool {
            let start = Date(gmtHour: hour)
            return weatherGaps.contains(start) || lacking.contains(hour) || unread?.holdsHour(starting: start) == true
        }
        // WeatherGaps finds the stretches of hours a window doesn't hold, so every hour not wanted
        // counts as held.
        let gaps = WeatherGaps(in: window, holding: window.hours.filter { !wanted($0) }.map(Date.init(gmtHour:)))
        requests = BackfillPlan(filling: gaps, now: now).requests.map(\.interval)
    }
}

extension [PressureReading] {
    /// The GMT hours these readings hold a weather reading with conditions in, but none with air
    /// quality too.
    var hoursLackingAirQuality: Set<Int> {
        let withConditions = filter { $0.source == .weather && $0.conditions != nil }
        let withAirQuality = Set(withConditions.filter { $0.airQuality != nil }.map(\.timestamp.gmtHour))
        return Set(withConditions.map(\.timestamp.gmtHour)).subtracting(withAirQuality)
    }

    /// One reading for each hour these readings hold the weather's conditions of but no air quality,
    /// carrying the air `answered` gives the hour, oldest first; none for an hour it gives none for.
    ///
    /// Each is a copy of one of the hour's weather readings with conditions, so compaction keeps it,
    /// with its air quality, over the reading it copies.
    func addingAirQuality(from answered: [Int: AirQuality]) -> [PressureReading] {
        let lacking = hoursLackingAirQuality
        var added: [Int: PressureReading] = [:]
        for reading in self where reading.source == .weather && reading.conditions != nil {
            let hour = reading.timestamp.gmtHour
            guard lacking.contains(hour), added[hour] == nil, let airQuality = answered[hour] else { continue }
            added[hour] = reading.carrying(airQuality)
        }
        return added.values.sorted { $0.timestamp < $1.timestamp }
    }
}

extension PressureReading {
    /// The same reading carrying `airQuality`, retrieved when it was.
    func carrying(_ airQuality: AirQuality?) -> PressureReading {
        PressureReading(
            pressure: pressure,
            timestamp: timestamp,
            source: source,
            location: location,
            conditions: conditions,
            airQuality: airQuality,
            elevation: elevation,
            retrievedAt: self.retrievedAt,
            deviceFamily: deviceFamily
        )
    }

    /// The same reading, retrieved at `retrievalTime`.
    func retrieved(at retrievalTime: Date) -> PressureReading {
        PressureReading(
            pressure: pressure,
            timestamp: timestamp,
            source: source,
            location: location,
            conditions: conditions,
            airQuality: airQuality,
            elevation: elevation,
            retrievedAt: retrievalTime,
            deviceFamily: deviceFamily
        )
    }
}

// Written again rather than shared with WeatherHistory, which counts hours alike but keeps its
// counting to itself: the lines are few.
extension Date {
    /// The number of whole GMT hours since the Unix epoch at the start of the hour this falls in.
    var gmtHour: Int {
        Int((timeIntervalSince1970 / 3_600).rounded(.down))
    }

    /// The start of GMT hour `gmtHour`, counted from the Unix epoch.
    init(gmtHour: Int) {
        self.init(timeIntervalSince1970: TimeInterval(gmtHour) * 3_600)
    }
}

extension DateInterval {
    /// The GMT hours that start within this interval, its start and its end included, as
    /// `WeatherGaps` counts a window's hours.
    var hours: StrideThrough<Int> {
        stride(from: Int((start.timeIntervalSince1970 / 3_600).rounded(.up)), through: end.gmtHour, by: 1)
    }

    /// The GMT hours that start at or after this interval's start and before its end.
    var hoursStartingWithin: Range<Int> {
        let first = Int((start.timeIntervalSince1970 / 3_600).rounded(.up))
        return first ..< max(first, Int((end.timeIntervalSince1970 / 3_600).rounded(.up)))
    }

    /// Whether the hour starting at `start` starts at or after this interval's start and before its
    /// end.
    func holdsHour(starting start: Date) -> Bool {
        start >= self.start && start < end
    }
}
