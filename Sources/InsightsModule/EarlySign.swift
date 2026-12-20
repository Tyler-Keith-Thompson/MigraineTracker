import Foundation

/// An event that came before some of the episodes an ``EarlyLook`` looks at, and how often it came
/// before the person's ordinary days before them.
public struct EarlySign: Hashable, Sendable {
    /// The event.
    public let exposure: Exposure
    /// When each episode it came before started, latest first.
    public let episodeStarts: [Date]
    /// How often it came before the ordinary days of the 90 days before the episodes looked at.
    public let baseRate: BaseRate

    /// A sign as given.
    ///
    /// - Parameters:
    ///   - exposure: The event.
    ///   - episodeStarts: When each episode it came before started, latest first.
    ///   - baseRate: How often it came before the ordinary days before the episodes looked at.
    public init(exposure: Exposure, episodeStarts: [Date], baseRate: BaseRate) {
        self.exposure = exposure
        self.episodeStarts = episodeStarts
        self.baseRate = baseRate
    }
}
