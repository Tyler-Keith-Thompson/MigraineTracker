import Clocks
import DependencyInjection

extension Container {
    // Unique: the clock holds nothing, so each resolution may as well make its own. Named for the
    // module, as the app may register a `clock` of its own.
    /// The clock the weather fill waits between fills on while the app is open: the continuous
    /// clock, which a test replaces with one it advances by hand.
    public static let historyBackfillClock = Factory { AnyClock(ContinuousClock()) }
}
