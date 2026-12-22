import TrainingSetModule

/// The hours a hunch is read over for a notification: the history's of the day up to now, and the
/// forecast's after them.
struct HunchHours {
    /// The examples of the day up to now.
    let examples: [TrainingExample]
    /// The forecast's hours the history doesn't hold yet.
    let forecastHours: [TrainingSet.ForecastHour]
    /// Whether the forecast was read: `false` when it couldn't be, or didn't answer in time.
    let forecastRead: Bool
}
