import Clocks
import DependencyInjection

extension Container {
    // Unique: the clock holds nothing, so each resolution may as well make its own. Named for the
    // module, as the app may register a `clock` of its own.
    /// The clock the insights screen times how long a refresh runs before it says it is updating by:
    /// the continuous clock, which a test replaces with one it advances by hand.
    public static let insightsClock = Factory { AnyClock(ContinuousClock()) }
}
