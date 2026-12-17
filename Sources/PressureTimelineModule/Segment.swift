extension PressureTimeline {
    /// A run of a timeline's points in adjacent buckets, which a chart joins with one line.
    public struct Segment: Hashable, Sendable {
        /// The points, oldest first, each a bucket after the one before it.
        public let points: [Point]
    }
}
