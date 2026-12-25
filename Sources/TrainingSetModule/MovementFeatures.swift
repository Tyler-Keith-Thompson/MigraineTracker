import Foundation
import WatchMovement

extension TrainingExample {
    /// How much the person's watch moved over the 24 hours before the hour, and how that compares
    /// with the day before.
    ///
    /// Only an hour of movement that had arrived on the iPhone by the example's hour counts, and only
    /// while the watch looked worn. The levels are `nil` under 3 such hours, and the changes under 3
    /// clock hours held on both days.
    public struct MovementFeatures: Hashable, Sendable {
        /// The mean movement over the 24 hours, in thousandths of the earth's gravity.
        public let movement: Double?
        /// The share of the time recorded in them that the watch lay still, 0 through 1.
        public let stillShare: Double?
        /// How much more the watch moved than in the same clock hours a day before, over the hours
        /// held on both days.
        public let movementChange: Double?
        /// How much greater the share of the time still was than in the same clock hours a day before,
        /// over the hours held on both days.
        public let stillShareChange: Double?

        /// The movement's features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - movement: The mean movement over the 24 hours before the hour.
        ///   - stillShare: The share of the time recorded in them spent still.
        ///   - movementChange: The movement's change from the same clock hours a day before.
        ///   - stillShareChange: The still share's change from the same clock hours a day before.
        public init(movement: Double? = nil, stillShare: Double? = nil, movementChange: Double? = nil, stillShareChange: Double? = nil) {
            self.movement = movement
            self.stillShare = stillShare
            self.movementChange = movementChange
            self.stillShareChange = stillShareChange
        }

        /// The movement up to `hour`, counted in hours since 1970, from `levels`.
        init(levels: MovementLevels, at hour: Int) {
            let day = levels.day(before: hour)
            let change = levels.change(before: hour)
            self.init(
                movement: day?.movement,
                stillShare: day?.stillShare,
                movementChange: change?.movement,
                stillShareChange: change?.stillShare
            )
        }
    }
}

// An hour reaches the iPhone only when the person opens the watch app again within three days, often to
// log a migraine. An example that counted every hour the history holds now would learn from whether
// the app was opened after it, which says a migraine came; so each reads only what had arrived by its
// own hour, as a prediction made then would have. That leaves few of the latest hours, hence a whole
// day of them, and 3 enough. Rejected: the three hours before, which had rarely arrived.
/// The watch's movement in each hour it was worn, by hours since 1970.
struct MovementLevels {
    /// How many hours before an example's its movement is read over.
    static let spanInHours = 24
    /// How many of them, or of the clock hours held on both days, there must be.
    static let fewestHours = 3

    private let worn: [Int: ReceivedMovementHour]

    /// The levels `hours` give. An hour the watch doesn't look worn in, one that doesn't start on a
    /// whole hour, and one whose figures no hour can have count for nothing; of two with the same
    /// start, the one with more seconds recorded counts, from when that one arrived.
    init(_ hours: [ReceivedMovementHour]) {
        worn = hours.reduce(into: [:]) { worn, received in
            let hour = received.hour
            guard hour.isWorn, hour.meanMovement.isFinite, hour.meanMovement >= 0,
                  (1 ... 3_600).contains(hour.recordedSeconds), (0 ... 60).contains(hour.stillMinutes),
                  let index = Int(exactly: hour.start.timeIntervalSince1970 / HourlyLevels.secondsPerHour)
            else { return }
            if let kept = worn[index], kept.hour.recordedSeconds >= hour.recordedSeconds { return }
            worn[index] = received
        }
    }

    // Each hour weighs by its time recorded, as its mean is over that time alone.
    /// The movement over the day before `hour`, or `nil` when fewer than 3 of its hours were known by
    /// then.
    func day(before hour: Int) -> MovementSpan? {
        let hours = (hour - Self.spanInHours ..< hour).compactMap { known($0, by: hour) }
        guard hours.count >= Self.fewestHours else { return nil }
        let seconds = Double(hours.reduce(0) { $0 + $1.recordedSeconds })
        let movement = hours.reduce(0) { $0 + $1.meanMovement * Double($1.recordedSeconds) } / seconds
        // A still minute counts whole though the recording may have started partway through it.
        let still = Double(hours.reduce(0) { $0 + $1.stillMinutes } * 60) / seconds
        return MovementSpan(movement: movement, stillShare: min(still, 1))
    }

    // Hour by hour, both sides of a pair under one weight, the time recorded in the shorter: each day
    // weighed by its own time would count a night more on the day that recorded more of it, and the
    // change would hold the difference between night and day.
    /// How the day before `hour` differs from the one before it, over the clock hours known on both by
    /// then, or `nil` under 3 of them.
    func change(before hour: Int) -> MovementSpan? {
        let pairs = (hour - Self.spanInHours ..< hour).compactMap { index -> MovementPair? in
            guard let now = known(index, by: hour), let dayBefore = known(index - 24, by: hour) else { return nil }
            return MovementPair(now: now, dayBefore: dayBefore)
        }
        guard pairs.count >= Self.fewestHours else { return nil }
        let weight = pairs.reduce(0) { $0 + $1.weight }
        let movement = pairs.reduce(0) { $0 + $1.movementChange * $1.weight } / weight
        let stillShare = pairs.reduce(0) { $0 + $1.stillShareChange * $1.weight } / weight
        return MovementSpan(movement: movement, stillShare: stillShare)
    }

    // A caller's range ends at the example's hour, so an hour it asks for had ended by then.
    /// The hour at `index` when it had arrived by the start of the hour `hour`, just then included.
    private func known(_ index: Int, by hour: Int) -> MovementHour? {
        guard let received = worn[index],
              received.receivedAt.timeIntervalSince1970 <= Double(hour) * HourlyLevels.secondsPerHour
        else { return nil }
        return received.hour
    }
}

/// The watch's movement over a day, or its difference between two.
struct MovementSpan {
    /// The mean movement, in thousandths of gravity.
    let movement: Double
    /// The share of the time recorded that the watch lay still.
    let stillShare: Double
}

/// The same clock hour on two days that follow each other.
private struct MovementPair {
    let now: MovementHour
    let dayBefore: MovementHour

    /// The seconds recorded in the shorter of the two.
    var weight: Double {
        Double(min(now.recordedSeconds, dayBefore.recordedSeconds))
    }

    var movementChange: Double {
        now.meanMovement - dayBefore.meanMovement
    }

    var stillShareChange: Double {
        now.stillShare - dayBefore.stillShare
    }
}

extension MovementHour {
    /// The share of the time recorded in the hour that the watch lay still, at most 1, as a still
    /// minute counts whole though only part of it may have been recorded.
    fileprivate var stillShare: Double {
        min(Double(stillMinutes * 60) / Double(recordedSeconds), 1)
    }
}
