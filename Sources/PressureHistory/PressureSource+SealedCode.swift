import BarometerService

extension PressureSource {
    // A byte of its own per source rather than the raw value's text, whose length differs from one
    // source to the next. Codes are never reused: a source that goes keeps its code unassigned.
    // Hourly summaries name their source by the same codes. 3 is kept for the forecast, which the
    // history refuses before it seals anything, so no version writes it.
    /// The byte a sealed reading names this source by.
    var code: UInt8 {
        switch self {
        case .barometer: 1
        case .weather: 2
        case .forecast: 3
        }
    }

    /// The source `code` names, or nil when it names none the history keeps: a code this version
    /// doesn't know, or the forecast's.
    init?(code: UInt8) {
        switch code {
        case 1: self = .barometer
        case 2: self = .weather
        // The forecast's 3 too: no version keeps a forecast, so a record naming one wasn't written
        // by the history, and is left unread like one of a source this version doesn't know.
        default: return nil
        }
    }
}
