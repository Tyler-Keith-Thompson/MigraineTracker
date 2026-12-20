// What the app tracks, and what it never does. Usage alone: which screens the person opens, whether
// they finished or skipped the introduction, the units they pick and whether they turn sync on or
// off. Never an entry they log, its kind or triggers, their main kind of pain, a pressure, a
// location, their Health or calendar data, a risk or anything worked out from those: each is
// health data, or says where the person is. Logging a pain entry isn't tracked either, not even
// that one was logged, nor turning the calendar or Health on, since each says something of the
// person's health. Rejected: a log event carrying the kind (health data), and one without it (how
// often the person is in pain).
/// The name of each screen the app tracks a view of, through Traffluent's `trackScreen(_:)`.
public enum ScreenName: String, CaseIterable, Sendable {
    /// The pressure now, the risk and the one-tap log.
    case home = "Home"
    /// The charts and the log.
    case history = "History"
    /// What tended to come before the person's pain.
    case insights = "Insights"
    /// The settings.
    case settings = "Settings"
    /// The introduction.
    case onboarding = "Onboarding"
}
