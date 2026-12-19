import DependencyInjection
import Foundation

extension Container {
    // A dependency, as the clock is: the time features count in its time zone and its region's
    // holidays, which a test fixes. Autoupdating, so the cached service follows the person's moves.
    /// The calendar the risk's time features count in, its locale's region naming the holidays:
    /// the person's own, `Calendar.autoupdatingCurrent`.
    public static let migraineRiskCalendar = Factory { Calendar.autoupdatingCurrent }
}
