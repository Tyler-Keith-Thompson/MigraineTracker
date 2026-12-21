import BarometerService

extension PressureTimeline {
    /// A run of a timeline's points in adjacent buckets, which a chart joins with one line.
    public struct Segment: Hashable, Sendable {
        /// The points, oldest first, each a bucket after the one before it.
        public let points: [Point]
        /// The family of the device whose barometer took every point's readings, or `nil` for a
        /// line of another source.
        public let deviceFamily: DeviceFamily?

        /// A run of `points` taken on devices of `deviceFamily`.
        init(points: [Point], deviceFamily: DeviceFamily? = nil) {
            self.points = points
            self.deviceFamily = deviceFamily
        }
    }
}
