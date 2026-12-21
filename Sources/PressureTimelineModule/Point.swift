import BarometerService
import Foundation

extension PressureTimeline {
    /// One point of a pressure timeline: the mean pressure over one bucket of time.
    public struct Point: Hashable, Sendable {
        /// When the bucket starts.
        public let time: Date
        /// The mean of the bucket's pressures, in the timeline's unit.
        public let pressure: Measurement<UnitPressure>
        /// Where the barometer was at the earliest reading the mean counts, or `nil` when that isn't
        /// known or the timeline is another source's.
        public let place: Coordinate?

        /// The point of a bucket starting at `time`, at `pressure`, read at `place`.
        init(time: Date, pressure: Measurement<UnitPressure>, place: Coordinate? = nil) {
            self.time = time
            self.pressure = pressure
            self.place = place
        }
    }
}
