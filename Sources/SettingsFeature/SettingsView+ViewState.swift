extension SettingsView {
    // In a file of its own, as the screen's file is at its length limit.
    /// What the screen shows: a case for each state it can be in.
    enum ViewState: Equatable {
        /// The list, and the page pushed over it, if any.
        case settings
        /// The onboarding, shown again.
        case onboarding
        /// The studies the onboarding cites.
        case sources
    }
}
