import FeatureFlags

/// A flag as the vendor holds it: the value it answers with and the flag's payload.
struct PostHogFlag: Hashable, Sendable {
    /// A multivariate flag's variant as text, any other flag as whether it is on.
    let value: FlagValue
    /// The flag's payload for that value, or `nil` when it has none.
    let payload: FlagValue?
}
