import Clocks
import DependencyInjection

extension Container {
    // Unique: the clock holds nothing, so each resolution may as well make its own. Named for the
    // module, as the app may register a `clock` of its own.
    /// The clock the home screen times how long it offers Undo and how long it waits for the log, read
    /// before a save, and for the forecast by: the continuous clock, which a test replaces with one it
    /// advances by hand.
    public static let homeClock = Factory { AnyClock(ContinuousClock()) }
}
