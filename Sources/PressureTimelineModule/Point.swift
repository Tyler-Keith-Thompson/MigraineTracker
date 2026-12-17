import Foundation

extension PressureTimeline {
    /// One point of a pressure timeline: the mean pressure over one bucket of time.
    public struct Point: Hashable, Sendable {
        /// When the bucket starts.
        public let time: Date
        /// The mean of the bucket's pressures, in the timeline's unit.
        public let pressure: Measurement<UnitPressure>
    }
}
