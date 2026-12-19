import DependencyInjection
import Foundation

extension Container {
    // A dependency, as the risk service's is: the controls are matched by its weeks, which a test
    // fixes. Named for the module, as the risk service names its own.
    /// The calendar the insights match each episode's controls in, its locale's region naming the
    /// holidays: the person's own, `Calendar.autoupdatingCurrent`.
    public static let insightsCalendar = Factory { Calendar.autoupdatingCurrent }
}
