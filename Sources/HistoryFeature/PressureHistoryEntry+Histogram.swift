import BarometerService
import PressureHistory

extension PressureHistoryEntry {
    // The histogram counts the barometer by the minute, and an hour summed up stands for the minutes
    // that held a reading, one reading each, so it counts as that many minutes at its mean: its count,
    // up to the hour's 60, one reading at the start of each. Rejected: 60 minutes for every hour,
    // which would count an hour the app was open for five minutes as a whole hour at one pressure;
    // and one minute per hour, which would let years of summaries barely show beside 90 days of
    // minutes. The histogram module stays unaware of summaries, as it knows only readings.
    /// The readings the histogram counts for this entry: the reading itself, or one reading at the
    /// hour's mean for each minute the hour's summary stands for.
    var countedReadings: [PressureReading] {
        switch self {
        case .reading(let reading):
            [reading]
        case .hourly(let hourly):
            (0 ..< min(max(hourly.count, 0), 60)).map { minute in
                PressureReading(
                    pressure: hourly.mean,
                    timestamp: hourly.start.addingTimeInterval(Double(minute) * 60),
                    source: hourly.source,
                    location: hourly.location,
                    deviceFamily: hourly.deviceFamily
                )
            }
        }
    }
}
