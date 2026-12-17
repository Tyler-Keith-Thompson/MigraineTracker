import Clocks
import DependencyInjection

extension Container {
    // Unique: the clock holds nothing, so each resolution may as well make its own. Named for the
    // module, as the app and the home screen register clocks of their own.
    /// The clock the history screen times how long it offers Undo by after a migraine is added: the
    /// continuous clock, which a test replaces with one it advances by hand.
    public static let historyClock = Factory { AnyClock(ContinuousClock()) }
}
