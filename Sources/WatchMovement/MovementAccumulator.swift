import Foundation

// A running mean and variance a minute (Welford's method) rather than the samples: an hour holds
// 180,000 of them, more than a watch app should keep in memory. The spread is the size's alone,
// not each axis's as van Hees' non-wear test has it, so one number a sample is enough.
// A value the reader hands to the sensor and gets back with more samples added, so an hour half read
// can wait in memory for the rest.
/// One hour's movement, worked out a sample at a time in constant memory, whatever order the samples
/// come in.
package struct MovementAccumulator: Sendable {
    /// The start of the hour, a whole hour of UTC.
    package let start: Date
    private var minutes = [MinuteSpread](repeating: MinuteSpread(), count: 60)
    private var recordedSeconds = [Bool](repeating: false, count: 3_600)
    private var movement = 0.0
    private var sampleCount = 0

    // van Hees 2011: the spread a wrist-worn accelerometer lying on a table stays under.
    /// The standard deviation of the acceleration's size below which a minute is still, in gravities.
    static let stillDeviation = 0.013

    /// An hour with no sample yet.
    ///
    /// - Parameter start: The start of the hour, a whole hour of UTC.
    package init(hourStarting start: Date) {
        self.start = start
    }

    /// Adds one sample; one outside the hour, or whose size isn't a finite number, is passed over.
    ///
    /// - Parameters:
    ///   - xAxis: The acceleration along the watch's x axis, in gravities, gravity included.
    ///   - yAxis: The same along its y axis.
    ///   - zAxis: The same along its z axis.
    ///   - date: When it was taken.
    package mutating func add(x xAxis: Double, y yAxis: Double, z zAxis: Double, at date: Date) {
        let size = (xAxis * xAxis + yAxis * yAxis + zAxis * zAxis).squareRoot()
        let offset = date.timeIntervalSince(start)
        guard size.isFinite, offset >= 0, offset < MovementHour.duration else { return }
        let second = Int(offset)
        recordedSeconds[second] = true
        minutes[second / 60].add(size)
        movement += max(size - 1, 0)
        sampleCount += 1
    }

    /// The hour's movement so far, or nil before its first sample.
    package var hour: MovementHour? {
        guard sampleCount > 0 else { return nil }
        let recorded = minutes.filter { $0.count > 0 }
        let still = recorded.count { $0.standardDeviation < Self.stillDeviation }
        return MovementHour(
            start: start,
            recordedSeconds: recordedSeconds.count { $0 },
            meanMovement: movement / Double(sampleCount) * 1_000,
            stillMinutes: still,
            isWorn: still < recorded.count
        )
    }
}

/// The running mean and spread of one minute's sizes.
private struct MinuteSpread: Sendable {
    private(set) var count = 0
    private var mean = 0.0
    private var squaredDistance = 0.0

    mutating func add(_ size: Double) {
        count += 1
        let distance = size - mean
        mean += distance / Double(count)
        squaredDistance += distance * (size - mean)
    }

    /// The population standard deviation of the sizes added, 0 before any.
    var standardDeviation: Double {
        count == 0 ? 0 : (squaredDistance / Double(count)).squareRoot()
    }
}
