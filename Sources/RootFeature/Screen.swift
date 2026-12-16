/// A screen the bar at the bottom of the app goes to.
enum Screen: CaseIterable, Hashable {
    /// The pressure now.
    case home
    /// The pressure and migraines recorded.
    case history
    /// The unit pressure shows in.
    case settings
}
