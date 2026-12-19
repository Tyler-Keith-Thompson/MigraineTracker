extension TrainingExample {
    // The local solar time (the longitude's hours) rather than the time zone's name: no map of time
    // zones is on the device without a database of their borders, and the body's clock follows the
    // sun, which the solar time is. It is within an hour or so of the clock's zone almost everywhere.
    // Rejected: a database of zone borders (megabytes for a feature), asking a geocoder (the
    // location would leave the device), the device's own time zone recorded with each reading (a new
    // field in every sealed reading, and the weather's readings are filled where the person is now,
    // not where they were), and the weather source's UTC offset (the same new field).
    /// How far the person travelled before an hour: how far the time where they were moved, and
    /// how far the ground's height did.
    ///
    /// A change smaller than a trip's counts as none: under 2 hours of time, which a day's drive
    /// can't reach, and under 500 meters of height, which a hill can. Each is `nil` when the history
    /// holds no location for the hour, or none for the hours before it.
    public struct TravelFeatures: Hashable, Sendable {
        /// The shift of the local solar time from the hours of the last day to the hour, in hours,
        /// east positive: of every hour in the 24 before with a location, the one that differs most.
        /// From -12 through 12; 0 below 2 hours either way.
        public let timeZoneShiftOverDay: Double?
        /// The same over the last 72 hours, which the body's clock takes about as long to catch up
        /// with.
        public let timeZoneShiftOverThreeDays: Double?
        /// The change of the ground's height from the hours of the last day to the hour, in meters,
        /// up positive: of every hour in the 24 before with a height, the one that differs most; 0
        /// below 500 meters either way.
        public let elevationChangeOverDay: Double?

        /// The travel features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - timeZoneShiftOverDay: The solar time's shift over the last 24 hours, in hours.
        ///   - timeZoneShiftOverThreeDays: The solar time's shift over the last 72 hours, in hours.
        ///   - elevationChangeOverDay: The ground's height's change over the last 24 hours, in meters.
        public init(timeZoneShiftOverDay: Double? = nil, timeZoneShiftOverThreeDays: Double? = nil, elevationChangeOverDay: Double? = nil) {
            self.timeZoneShiftOverDay = timeZoneShiftOverDay
            self.timeZoneShiftOverThreeDays = timeZoneShiftOverThreeDays
            self.elevationChangeOverDay = elevationChangeOverDay
        }

        /// The features `track` gives at `hour`.
        init(track: LocationTrack, at hour: Int) {
            self.init(
                timeZoneShiftOverDay: track.timeZoneShift(at: hour, overHours: 24),
                timeZoneShiftOverThreeDays: track.timeZoneShift(at: hour, overHours: 72),
                elevationChangeOverDay: track.elevationChange(at: hour, overHours: 24)
            )
        }
    }
}
