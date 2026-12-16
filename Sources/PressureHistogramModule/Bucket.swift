import Foundation

extension PressureHistogram {
    /// One bar of a pressure histogram: a range of pressures and how many of the counted readings
    /// fell in it.
    public struct Bucket: Hashable, Sendable {
        /// The lowest pressure in the bucket, in the histogram's unit.
        public let lowerBound: Measurement<UnitPressure>
        /// The pressure the next bucket starts at, which this one doesn't hold, in the histogram's
        /// unit.
        public let upperBound: Measurement<UnitPressure>
        /// How many of the counted readings fell in the bucket: hours for the weather source,
        /// minutes for the barometer.
        public let count: Int
    }
}
