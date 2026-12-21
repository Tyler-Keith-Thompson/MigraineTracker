import Clocks
import DependencyInjection

extension Container {
    // Unique: the clock holds nothing, so each resolution may as well make its own. Named for the
    // module, as the app may register a `clock` of its own.
    /// The clock the risk service times its waits on, such as how long it waits for the forecast:
    /// the continuous clock, which a test replaces with one it advances by hand.
    public static let migraineRiskClock = Factory { AnyClock(ContinuousClock()) }
}
