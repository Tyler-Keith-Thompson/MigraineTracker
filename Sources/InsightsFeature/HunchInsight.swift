import Hunches
import InsightsModule

/// One of the person's hunches, and how it holds up against their history and the forecast.
struct HunchInsight: Hashable, Sendable {
    /// The hunch.
    let hunch: Hunch
    /// How it holds up.
    let check: HunchCheck
}

/// The person's hunches as the screen shows them: each checked, or that they couldn't be read.
enum HunchesShown: Hashable, Sendable {
    /// Each hunch kept, checked; and whether the forecast was read, so a hunch it doesn't hold in is
    /// told apart from one it couldn't say.
    case checked([HunchInsight], forecastRead: Bool)
    /// The hunches couldn't be read.
    case unreadable
}
