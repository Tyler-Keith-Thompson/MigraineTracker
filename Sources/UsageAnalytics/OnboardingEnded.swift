public import EventMacros

/// The person finished the introduction, or skipped it.
@Event(name: "onboarding_ended")
public struct OnboardingEnded: Equatable, ExplainedEvent {
    /// How the introduction ended.
    public var outcome: Outcome

    // A count of pages, never which ones: a page's name says nothing of what the person answered,
    // but a count is all that tells a whole introduction from the pages added since.
    // Defaulted, so a record kept before it existed still reads, as 0.
    /// How many pages this showing of the introduction held: every page the first time, the pages
    /// added since for a person who had seen the rest.
    public var pageCount: Int = 0

    /// How the introduction ended.
    public enum Outcome: String, Codable, CaseIterable, Sendable {
        /// The person went through its last page.
        case finished
        /// The person left it with Skip.
        case skipped
    }

    /// The event for an introduction of `pageCount` pages that ended as `outcome`.
    ///
    /// - Parameters:
    ///   - outcome: How it ended.
    ///   - pageCount: How many pages this showing held.
    public init(outcome: Outcome, pageCount: Int) {
        self.outcome = outcome
        self.pageCount = pageCount
    }

    /// What the event means, as Settings' record of what was shared says it.
    public static let explanation = EventExplanation(
        plainName: "Finished or skipped the introduction",
        properties: [
            "outcome": "Whether you went through the introduction to its end (finished) or left it with Skip (skipped).",
            "pageCount": "How many pages the introduction showed: every page the first time, or only the ones added since you last saw it."
        ]
    )
}
