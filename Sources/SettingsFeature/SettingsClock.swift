import Clocks
import DependencyInjection

extension Container {
    // Unique: the clock holds nothing, so each resolution may as well make its own. Named for the
    // module, as the app may register a `clock` of its own.
    /// The clock the settings time Health's answer about the medications by, to tell a list the person
    /// answered from one Health never showed: the continuous clock, which a test replaces with one it
    /// advances by hand.
    public static let settingsClock = Factory { AnyClock(ContinuousClock()) }
}
