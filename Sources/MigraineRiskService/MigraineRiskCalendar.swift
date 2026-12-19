import DependencyInjection
import Foundation
import TrainingSetModule

extension Container {
    // A dependency, as the clock is: the time features count in its time zone and its region's
    // holidays, which a test fixes. Autoupdating, so the cached service follows the person's moves.
    /// The calendar the risk's time features count in, its locale's region naming the holidays:
    /// the person's own, `Calendar.autoupdatingCurrent`.
    public static let migraineRiskCalendar = Factory { Calendar.autoupdatingCurrent }
}

extension _MigraineRiskService {
    // US-only, as the weather is: the holidays of another region aren't known, so they are missing
    // there rather than taken for none.
    /// The public holidays of `locale`'s region, or `nil` where the app doesn't know them.
    static func holidays(in locale: Locale) -> PublicHolidays? {
        locale.region == .unitedStates ? .unitedStatesFederal : nil
    }
}
