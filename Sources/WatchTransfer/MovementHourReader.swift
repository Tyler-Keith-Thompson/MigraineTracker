import Afluent
import DependencyInjection
import Foundation
import WatchMovement

// An hour's samples take a while to read, longer than the seconds the app may be in front, so what was
// read of an hour is kept in memory: a pass cut short is taken up by the next one at the slice it
// reached, for as long as the process lives. A finished hour stays too, until another is asked for, so
// one whose transfer was cut short or failed isn't read again.
//
// An actor, as the hour it holds is changed across the wait for each slice; the recorder asks for one
// hour at a time (its queue), so no two calls read the same slice.
/// Reads the hours the watch recorded, a few minutes at a time.
actor MovementHourReader {
    // Five minutes hold 15,000 samples, each an object Core Motion makes: an hour's at once would be
    // 180,000 of them alive until the read ended. A cancellation waits for one slice at most.
    /// How much of an hour is read at a time, in seconds.
    static let slice: TimeInterval = 5 * 60

    @ConstructorInjected(Container.movementSensor) private var sensor: MovementSensor
    /// The hour last asked for, as far as it was read.
    private var reading: Reading?

    // Each slice in a task of its own, which the caller's cancellation doesn't reach: Core Motion's read
    // can't be stopped, and a cancelled unit of work throws away what it finished.
    /// The movement recorded over the whole hour of UTC that starts at `start`, or nil when nothing was.
    ///
    /// Called again after a cancellation, it reads only the slices left, none when the hour was all read.
    ///
    /// - Throws: `CancellationError` when the task was cancelled before the last slice was read.
    func movement(inHourStarting start: Date) async throws -> MovementHour? {
        var reading = if let kept = self.reading, kept.accumulator.start == start {
            kept
        } else {
            Reading(accumulator: MovementAccumulator(hourStarting: start), readThrough: start)
        }
        let end = start.addingTimeInterval(MovementHour.duration)
        while reading.readThrough < end {
            try Task.checkCancellation()
            // From where the last slice ended, whose own last sample it leaves out, so each sample
            // counts once. The one at the very start of the hour, of 180,000, is missed.
            let sliceEnd = reading.readThrough.addingTimeInterval(Self.slice)
            let samples = sensor.movement(from: reading.readThrough, to: sliceEnd, addedTo: reading.accumulator)
            reading = Reading(accumulator: try await Task { try await samples.execute() }.value, readThrough: sliceEnd)
            self.reading = reading
        }
        return reading.accumulator.hour
    }

    /// An hour partly read.
    private struct Reading {
        /// What the samples read so far come to.
        let accumulator: MovementAccumulator
        /// The end of the last slice read, or the hour's start before the first.
        let readThrough: Date
    }
}
