import Foundation
import TrainingSetModule

// Each episode against the same clock hour of its own 90 days before rather than every hour of
// them: the temperature falls most evenings and the humidity rises most nights, so against every
// hour an evening episode would always look as if the air had cooled. The same clock hour, moved a
// day at a time in the person's calendar, keeps the daily cycle equal, so only what is unusual for
// that hour stands out. Each such day reads the same hours after it as the episode does, so a window
// of nine hours is compared with windows of nine hours. A day is left out when any hour its window
// reads is within a day of any episode, as the early look's ordinary hours are: an evening's window
// reaching into the next morning would otherwise count the hours before an episode as ordinary. A
// day is left out too when its window begins before the person began logging: no episode logged then
// doesn't mean none came.
/// The weather around episodes against the person's ordinary days at the same clock hour: what
/// ``WeatherAround`` holds.
struct HourMatching {
    /// The fewest hours of weather a tenth percentile of the pressure is read from: a week.
    static let fewestPercentileHours = 7 * 24
    /// The hours either side of a low that make its week: three and a half days.
    static let halfWeek = 84

    /// The features of each hour with a training example, by whole hours of UTC since 1970.
    private let features: [Int: TrainingExample.Features]
    /// The hours within a day of an episode's start.
    private let nearEpisodes: Set<Int>
    /// The first whole hour of UTC at or after the moment the person began logging.
    private let firstLoggedHour: Int
    /// The calendar whose clock hours the ordinary days are matched by.
    private let calendar: Calendar
    /// The person's tenth percentile of the weather's pressure, in hectopascals, or `nil` with under
    /// a week of hours.
    private let tenthPercentile: Double?
    /// The latest hour with a training example, or `nil` with none.
    private let latestHour: Int?

    /// The matching for episodes that started at `starts`, read from `features` in `calendar`, no
    /// hour before `loggingStart` ordinary.
    ///
    /// - Parameters:
    ///   - features: The features of each hour, by whole hours of UTC.
    ///   - starts: When every episode of the kind started.
    ///   - calendar: The calendar whose clock hours the ordinary days are matched by.
    ///   - loggingStart: When the person began logging, or `nil` when every hour of the history may
    ///     be ordinary.
    /// - Complexity: O(*e* log *e* + *n*) for *e* hours of features and *n* episodes.
    init(features: [Int: TrainingExample.Features], starts: [Date], calendar: Calendar, loggingStart: Date? = nil) {
        self.features = features
        self.calendar = calendar
        nearEpisodes = OrdinaryHours.hours(near: starts)
        firstLoggedHour = OrdinaryHours.firstHour(atOrAfter: loggingStart)
        latestHour = features.keys.max()
        // The nearest-rank percentile: a pressure the person has had, not one between two.
        let levels = features.values.map(\.weather.level).sorted()
        tenthPercentile = levels.count < Self.fewestPercentileHours
            ? nil
            : levels[max(0, Int((Double(levels.count) * 0.1).rounded(.up)) - 1)]
    }

    /// The weather around the episodes that started at `starts`, latest first, and what they had in
    /// common; `checkedExposures` of the early look's events had the days to say how rare they are.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before every episode is read.
    /// - Complexity: O(*k*·*d*·*h*) for *k* episodes, the *d* days looked back and the *h* hours a
    ///   window reads.
    func around(_ starts: [Date], checkedExposures: Int) throws(CancellationError) -> WeatherAround {
        var episodes: [EpisodeWeather] = []
        for start in starts {
            if Task.isCancelled {
                throw CancellationError()
            }
            if let weather = weather(at: start) {
                episodes.append(weather)
            }
        }
        return WeatherAround(episodes: episodes, summary: try summary(of: starts, checkedExposures: checkedExposures))
    }

    /// The weather around the episode that started at `start`, or `nil` without the pressure at its
    /// hour.
    func weather(at start: Date) -> EpisodeWeather? {
        guard let hour = CaseCrossover.hour(of: start), let level = features[hour]?.weather.level else { return nil }
        let days = sameClockHours(before: start)
        return EpisodeWeather(
            start: start,
            pressure: level,
            around: WeatherQuantity.allCases.compactMap { change(of: $0, around: hour, days: days) },
            low: lowAhead(from: hour)
        )
    }

    // A card reads the summary's window rather than the span up to the logged hour, so the two say
    // the same thing: the summary's "the temperature dropped about 20 °F" is the median of the cards'
    // "temperature −20 °F (6 h)". Rejected: the summary taking the median of the cards' spans up to
    // the logged hour, which would leave out the hours after it, when the pain may really have
    // begun, and could call a change shared that no card shows.
    /// The largest change in `quantity` either way over its span to any hour of the ``window`` from
    /// `hour` (the earlier of two as large), with its rate among `days`, or `nil` when the history
    /// doesn't hold it.
    private func change(of quantity: WeatherQuantity, around hour: Int, days: [Int]) -> QuantityChange? {
        guard let change = sizes(of: quantity, from: hour).max(by: { abs($0) < abs($1) }) else { return nil }
        let steady = abs(change) < quantity.smallestNotableChange
        let rate = steady ? nil : rate(of: change, of: quantity, from: days)
        return QuantityChange(quantity: quantity, change: change, rate: rate)
    }

    // Rarity describes a change rather than deciding whether it is said: the evening's cooling can
    // come around every episode and be common at that hour, and the person still wants to read that
    // it came, and that evenings often do it too.
    /// What the episodes that started at `starts` had in common: each ``WeatherChange`` that went its
    /// way by a notable change around most of them, rated against the ordinary days at the same
    /// hours; whether all three came together; the low; and the nearest day that matched in part.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before the nearest ordinary day is
    ///   found.
    func summary(of starts: [Date], checkedExposures: Int) throws(CancellationError) -> WeatherSummary {
        let hours = starts.compactMap(CaseCrossover.hour(of:))
        let days = Set(starts.flatMap(sameClockHours(before:)))
        var checked = checkedExposures
        var changes: [SharedChange] = []
        var floors: [WeatherChange: Double] = [:]
        for change in WeatherChange.allCases {
            let ordinary = days.filter { isOrdinary($0, through: Self.window) }.compactMap { extreme(of: change, from: $0) }
            let enough = ordinary.count >= OrdinaryHours.fewestDays
            if enough {
                checked += 1
            }
            let sizes = hours.compactMap { extreme(of: change, from: $0) }.filter(change.isNotable)
            guard Self.isMost(sizes.count, of: starts.count), let typical = sizes.median else { continue }
            let exposed = ordinary.filter { change.reaches($0, abs(typical)) }.count
            let rate = enough ? BaseRate(ordinaryDays: ordinary.count, exposedOrdinaryDays: exposed) : nil
            changes.append(SharedChange(change: change, episodes: sizes.count, typicalSize: typical, rate: rate))
            floors[change] = sizes.map(abs).min()
        }
        let lows = hours.compactMap(lowAhead(from:)).filter { $0.isNotable && $0.isSettled }
        let low = sharedLow(of: lows, among: starts.count)
        let together = hours.filter(cameTogether(from:)).count
        let allShared = changes.count == WeatherChange.allCases.count
        return WeatherSummary(
            starts: starts,
            changes: changes,
            together: allShared && Self.isMost(together, of: starts.count) ? together : nil,
            low: low,
            nearMiss: try nearMiss(of: starts, changes: changes, floors: floors, low: low, lowCeiling: lows.map(\.lowLevel).max()),
            checked: checked
        )
    }

    // Only a settled low: one still falling at the last hour the history holds would read as the
    // lowest of a week whose days after it haven't come. Only a notable one: the twice-daily tide
    // dips more than half a hectopascal most days, so a smaller fall would read as "kept falling"
    // after nearly any episode. Rejected: a low the week's lowest whatever its fall, as a flat week's
    // tidal dips tie for its lowest.
    /// The low the pressure kept falling to after most of the `episodes`, from `lows`, those after
    /// which it fell notably to a settled low; `nil` when after too few.
    private func sharedLow(of lows: [LowAhead], among episodes: Int) -> SharedLow? {
        guard Self.isMost(lows.count, of: episodes),
              let hours = lows.map({ Double($0.hoursToLow) }).median,
              let level = lows.map(\.lowLevel).median else {
            return nil
        }
        return SharedLow(
            episodes: lows.count,
            typicalHours: Int(hours.rounded()),
            typicalLevel: level,
            lowestOfWeek: lows.filter(\.isLowestOfWeek).count,
            belowTenthPercentile: lows.filter(\.isBelowTenthPercentile).count
        )
    }

    // A day "did the same" when it went as far as around one of the episodes, less what a steady
    // reading moves, as the low is matched: a day that cooled 9 °C does what an episode's 10 °C did,
    // where one that cooled 3 °C doesn't. The most parts of the weather matched whole first, so the
    // day that came closest to the episodes' weather is the one named, and only a day whose words can
    // say what it matched and what it missed. Then the most changes matched, then the nearest the
    // latest episode, as a day the person remembers.
    /// The ordinary hour nearest the episodes from which the hours after brought some but not all of
    /// `changes`, each at least as far as its floor in `floors` less a steady change, and `low`, the
    /// pressure falling at most `lowCeiling` and a steady change more: of those that matched at least
    /// one part of the weather whole (its shared change, and the low for the pressure) and missed
    /// another, the one matching the most parts, then the most changes; `nil` with fewer than two
    /// things shared or no such hour.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before every hour is tried.
    private func nearMiss(
        of starts: [Date],
        changes: [SharedChange],
        floors: [WeatherChange: Double],
        low: SharedLow?,
        lowCeiling: Double?
    ) throws(CancellationError) -> NearMiss? {
        let shared = changes.count + (low == nil ? 0 : 1)
        guard shared >= 2 else { return nil }
        // A candidate reads the windows of the changes after it and the low ahead of it, 24 hours at
        // most.
        let candidates = Set(starts.compactMap(CaseCrossover.hour(of:)).flatMap { hour in (hour - OrdinaryHours.lookBack) ..< hour })
            .filter { isOrdinary($0, through: 0 ... LowAhead.hours) && features[$0] != nil }
            .sorted(by: >)
        var best: (rank: (whole: Int, score: Int), miss: NearMiss)?
        for (index, candidate) in candidates.enumerated() {
            if index.isMultiple(of: 256), Task.isCancelled {
                throw CancellationError()
            }
            let matched = changes.map(\.change).filter { change in
                let floor = max(change.quantity.smallestNotableChange, (floors[change] ?? 0) - change.quantity.steadyBelow)
                return extreme(of: change, from: candidate).map { change.reaches($0, floor) } ?? false
            }
            let dayLow = lowAhead(from: candidate)
            let matchedLow = low.map { _ in
                guard let dayLow, let lowCeiling else { return false }
                return dayLow.keptFalling && dayLow.lowLevel <= lowCeiling + WeatherQuantity.pressure.steadyBelow
            }
            let score = matched.count + (matchedLow == true ? 1 : 0)
            let parts = Self.parts(of: changes, matched: matched, matchedLow: matchedLow)
            let whole = parts.filter(\.self).count
            // Every candidate is before the latest episode and they run latest first, so the first
            // hour with the best score is the nearest.
            guard whole > 0, parts.count > whole, (whole, score) > best?.rank ?? (0, 0) else { continue }
            best = ((whole, score), NearMiss(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                matched: matched,
                missed: changes.map(\.change).filter { !matched.contains($0) },
                matchedLow: matchedLow,
                low: dayLow,
                fellBefore: (features[candidate]?.weather.twelveHourChange ?? 0) <= -WeatherQuantity.pressure.steadyBelow
            ))
        }
        return best?.miss
    }

    /// Whether each part of the weather `changes` and a shared low name was matched whole by a day
    /// that brought `matched` and, for the low, `matchedLow`: its shared change, and the low for the
    /// pressure; the pressure, then the temperature, then the humidity, a part with nothing shared
    /// left out.
    private static func parts(of changes: [SharedChange], matched: [WeatherChange], matchedLow: Bool?) -> [Bool] {
        WeatherQuantity.allCases.compactMap { quantity in
            let shared = changes.map(\.change).filter { $0.quantity == quantity }
            let low = quantity == .pressure ? matchedLow : nil
            guard !shared.isEmpty || low != nil else { return nil }
            return shared.allSatisfy(matched.contains) && low != false
        }
    }

    /// The same clock hour as `start` on each of the 90 days before it, in the calendar, as whole
    /// hours of UTC; ``isOrdinary(_:through:)`` says which of them a window may read.
    private func sameClockHours(before start: Date) -> [Int] {
        (1 ... OrdinaryHours.lookBack / 24).compactMap { days in
            calendar.date(byAdding: .day, value: -days, to: start).flatMap(CaseCrossover.hour(of:))
        }
    }

    /// Whether `hour` is an ordinary one for a window that reads the hours `offsets` after it: none
    /// of them within a day of an episode or before the person began logging.
    private func isOrdinary(_ hour: Int, through offsets: ClosedRange<Int>) -> Bool {
        hour + offsets.lowerBound >= firstLoggedHour && !offsets.contains { nearEpisodes.contains(hour + $0) }
    }

    /// The change in `quantity` over `span` hours up to `hour`, or `nil` when the history doesn't
    /// hold it.
    private func change(of quantity: WeatherQuantity, over span: Int, at hour: Int) -> Double? {
        guard let features = features[hour] else { return nil }
        return switch quantity {
        case .pressure: features.weather.change(over: span)
        case .temperature: features.conditions.temperature?.change(over: span)
        case .humidity: features.conditions.relativeHumidity?.change(over: span)
        }
    }

    /// Of `days`, those whose window of hours is not within a day of an episode and holds a change in
    /// `quantity` over its span, and of those, the ones whose largest change the same way was at
    /// least `change`; `nil` with under a week of them.
    private func rate(of change: Double, of quantity: WeatherQuantity, from days: [Int]) -> BaseRate? {
        let falling = change < 0
        let extremes = days.filter { isOrdinary($0, through: Self.window) }.compactMap { extreme(of: quantity, falling: falling, from: $0) }
        guard extremes.count >= OrdinaryHours.fewestDays else { return nil }
        let asLarge = extremes.filter { falling ? $0 <= change : $0 >= change }
        return BaseRate(ordinaryDays: extremes.count, exposedOrdinaryDays: asLarge.count)
    }

    /// The hours after an hour a change around it may end at: the hour itself through 8 after.
    private static let window = 0 ... EpisodeWeather.hoursAfter

    /// The changes in `quantity` over its span to each hour of the ``window`` from `hour` the history
    /// holds, signed.
    private func sizes(of quantity: WeatherQuantity, from hour: Int) -> [Double] {
        Self.window.compactMap { self.change(of: quantity, over: quantity.span, at: hour + $0) }
    }

    /// The largest change `change`'s quantity made its way over its span to any hour of the
    /// ``window`` from `hour`, signed; `nil` when the history holds none of them.
    private func extreme(of change: WeatherChange, from hour: Int) -> Double? {
        extreme(of: change.quantity, falling: change.isFall, from: hour)
    }

    /// The lowest change in `quantity` over its span to any hour of the ``window`` from `hour` when
    /// `falling`, else the highest; `nil` when the history holds none of them.
    private func extreme(of quantity: WeatherQuantity, falling: Bool, from hour: Int) -> Double? {
        let sizes = sizes(of: quantity, from: hour)
        return falling ? sizes.min() : sizes.max()
    }

    // Over 6 hours each, the span of the temperature's and the humidity's own changes, so "all within
    // the same 6 hours" says what was measured.
    /// Whether at an hour of the ``window`` from `hour` the pressure, the temperature and the humidity
    /// had each gone its way by a notable change over the 6 hours to it.
    private func cameTogether(from hour: Int) -> Bool {
        Self.window.contains { offset in
            WeatherChange.allCases.allSatisfy { change in
                self.change(of: change.quantity, over: 6, at: hour + offset).map(change.isNotable) ?? false
            }
        }
    }

    /// Of the `hours` after `hour`, how many the history reaches.
    private func hoursKnown(after hour: Int, upTo hours: Int) -> Int {
        guard let latestHour else { return 0 }
        return max(0, min(hours, latestHour - hour))
    }

    /// Where the pressure went in the 24 hours after `hour`, or `nil` without the pressure at `hour`
    /// or any hour after it in the history.
    func lowAhead(from hour: Int) -> LowAhead? {
        let known = hoursKnown(after: hour, upTo: LowAhead.hours)
        guard let start = features[hour]?.weather.level, known > 0 else { return nil }
        var low = start
        var hoursToLow = 0
        for offset in 1 ... known {
            if let level = features[hour + offset]?.weather.level, level < low {
                low = level
                hoursToLow = offset
            }
        }
        let lowHour = hour + hoursToLow
        let roseAfter = (hoursToLow ... known).contains { offset in features[hour + offset].map { $0.weather.level > low } ?? false }
        let week = ((lowHour - Self.halfWeek) ... (lowHour + Self.halfWeek)).compactMap { features[$0]?.weather.level }
        return LowAhead(
            startLevel: start,
            lowLevel: low,
            hoursToLow: hoursToLow,
            hoursKnown: known,
            roseAfter: roseAfter,
            isLowestOfWeek: week.allSatisfy { $0 >= low },
            isBelowTenthPercentile: tenthPercentile.map { low <= $0 } ?? false
        )
    }

    /// Whether `count` is most of `total`: more than half.
    private static func isMost(_ count: Int, of total: Int) -> Bool {
        count * 2 > total
    }
}

extension TrainingExample.SeriesFeatures {
    /// The change over the last `span` hours: 3, 6, 12 or 24; `nil` for any other.
    fileprivate func change(over span: Int) -> Double? {
        switch span {
        case 3: threeHourChange
        case 6: sixHourChange
        case 12: twelveHourChange
        case 24: twentyFourHourChange
        default: nil
        }
    }
}

extension TrainingExample.ConditionFeatures {
    /// The change over the last `span` hours: 3, 6, 12 or 24; `nil` for any other.
    fileprivate func change(over span: Int) -> Double? {
        switch span {
        case 3: threeHourChange
        case 6: sixHourChange
        case 12: twelveHourChange
        case 24: twentyFourHourChange
        default: nil
        }
    }
}

extension Array where Element == Double {
    /// The median, the mean of the middle two for an even count; `nil` when empty.
    fileprivate var median: Double? {
        guard !isEmpty else { return nil }
        let sorted = sorted()
        let middle = count / 2
        return count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
