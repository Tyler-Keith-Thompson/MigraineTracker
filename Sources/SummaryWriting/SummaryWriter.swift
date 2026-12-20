import DependencyInjection
import Mockable

/// Writes a summary's facts as a few plain sentences, on the device.
@Mockable
public protocol SummaryWriter: Sendable {
    /// The sentences for `draft`: the writer's own words when they keep every fact and add none
    /// (``SummaryDraft/accepts(_:)``), else the template's.
    ///
    /// - Parameter draft: The facts and the template's sentences.
    /// - Returns: Sentences saying the draft's facts.
    func write(_ draft: SummaryDraft) async -> String
}

extension Container {
    // Unique: the writer keeps nothing between summaries; each one opens a session of its own.
    /// The writer of the insights' summary: Apple's on-device language model where the device has
    /// it, the template elsewhere.
    public static let summaryWriter = Factory { _SummaryWriter() as SummaryWriter }
}
