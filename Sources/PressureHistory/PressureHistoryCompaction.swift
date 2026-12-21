/// What one run of ``PressureHistoryStore/compact(now:)`` changed.
public struct PressureHistoryCompaction: Sendable, Hashable {
    /// The readings removed for following an earlier one from the same source in the same minute,
    /// or for being an iPad's barometer reading of a minute, or of an hour summed up, the iPhone's
    /// holds.
    public let thinnedReadings: Int
    /// The barometer readings folded into hourly summaries.
    public let summarizedReadings: Int
    /// The hourly summaries written, each new or merged with the hour's earlier ones.
    public let summarizedHours: Int
    /// The iPad's hourly summaries removed for an hour the iPhone's barometer readings or summaries
    /// hold.
    public let displacedSummaries: Int

    /// A run's changes, as given.
    ///
    /// - Parameters:
    ///   - thinnedReadings: The readings removed as a later reading in their source's minute.
    ///   - summarizedReadings: The readings folded into hourly summaries.
    ///   - summarizedHours: The hourly summaries written.
    ///   - displacedSummaries: The iPad's summaries removed for the iPhone's; none unless given.
    public init(thinnedReadings: Int, summarizedReadings: Int, summarizedHours: Int, displacedSummaries: Int = 0) {
        self.thinnedReadings = thinnedReadings
        self.summarizedReadings = summarizedReadings
        self.summarizedHours = summarizedHours
        self.displacedSummaries = displacedSummaries
    }

    /// A run that changed nothing.
    public static let unchanged = PressureHistoryCompaction(thinnedReadings: 0, summarizedReadings: 0, summarizedHours: 0)

    /// The changes of this run and `other` together.
    func adding(_ other: PressureHistoryCompaction) -> PressureHistoryCompaction {
        PressureHistoryCompaction(
            thinnedReadings: thinnedReadings + other.thinnedReadings,
            summarizedReadings: summarizedReadings + other.summarizedReadings,
            summarizedHours: summarizedHours + other.summarizedHours,
            displacedSummaries: displacedSummaries + other.displacedSummaries
        )
    }
}
