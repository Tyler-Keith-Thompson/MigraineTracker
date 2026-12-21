import Foundation

/// A point of a timeline, standing at the start of the bucket of time it is the mean of.
protocol TimedPoint {
    /// When the point's bucket starts.
    var time: Date { get }
}

extension PressureTimeline.Point: TimedPoint { }

extension PressureTimeline.FamilyPoint: TimedPoint {
    var time: Date {
        point.time
    }
}

extension ConditionTimeline.Point: TimedPoint { }

extension Array where Element: TimedPoint {
    // Each point's time is a whole number of whole-second widths from the reference date, exact in a
    // double, so the next bucket's start is exactly a width on.
    /// The points, in order, split into runs of buckets `width` seconds apart, each also ended
    /// where `joins` says a point doesn't join the one before it.
    func runs(width: TimeInterval, joins: (Element, Element) -> Bool = { _, _ in true }) -> [[Element]] {
        reduce(into: [[Element]]()) { runs, point in
            if let previous = runs.last?.last, previous.time.addingTimeInterval(width) == point.time, joins(previous, point) {
                runs[runs.count - 1].append(point)
            } else {
                runs.append([point])
            }
        }
    }
}
