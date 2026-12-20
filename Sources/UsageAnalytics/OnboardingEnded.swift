public import EventMacros

/// The person finished the introduction, or skipped it.
@Event(name: "onboarding_ended")
public struct OnboardingEnded: Equatable {
    /// How the introduction ended.
    public var outcome: Outcome

    /// How the introduction ended.
    public enum Outcome: String, Codable, CaseIterable, Sendable {
        /// The person went through its last page.
        case finished
        /// The person left it with Skip.
        case skipped
    }

    /// The event for an introduction that ended as `outcome`.
    ///
    /// - Parameter outcome: How it ended.
    public init(outcome: Outcome) {
        self.outcome = outcome
    }
}
