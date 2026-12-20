import Foundation
import TrainingSetModule

// Each episode against the same clock hour of its own 90 days before rather than every hour of
// them: the temperature falls most evenings and the humidity rises most nights, so against every
// hour an evening episode would always look as if the air had cooled. The same clock hour, moved a
// day at a time in the person's calendar, keeps the daily cycle equal, so only what is unusual for
// that hour stands out. Each such day reads the same hours after it as the episode does, so a window
// of nine hours is compared with windows of nine hours. A day is left out when any hour its window
// reads is within a day of any episode, as the early look's ordinary hours are: an evening's window
// reaching into the next morning would otherwise count the hours before an episode as ordinary.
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
    /// The calendar whose clock hours the ordinary days are matched by.
    private let calendar: Calendar
    /// The person's tenth percentile of the weather's pressure, in hectopascals, or `nil` with under
    /// a week of hours.
    private let tenthPercentile: Double?
    /// The latest hour with a training example, or `nil` with none.
    private let latestHour: Int?

    /// The matching for episodes that started at `starts`, read from `features` in `calendar`.
    ///
    /// - Complexity: O(*e* log *e* + *n*) for *e* hours of features and *n* episodes.
    init(features: [Int: TrainingExample.Features], starts: [Date], calendar: Calendar) {
        self.features = features
        self.calendar = calendar
        nearEpisodes = OrdinaryHours.hours(near: starts)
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
        let before = WeatherQuantity.allCases.flatMap { quantity in
            ChangeBefore.spans.compactMap { span -> ChangeBefore? in
                guard let change = change(of: quantity, over: span, at: hour) else { return nil }
                let steady = abs(change) < quantity.smallestNotableChange
                let rate = steady ? nil : rate(of: change, of: quantity, over: span, at: days)
                return ChangeBefore(quantity: quantity, hours: span, change: change, rate: rate)
            }
        }
        let after = HourMatchedEvent.allCases.filter { $0 != .pressureLow }.compactMap { event -> EventOccurrence? in
            let hours = 1 ... event.hoursAfter
            guard let window = window(of: event, from: hour, through: hours), window.exposed else { return nil }
            return EventOccurrence(event: event, size: window.extreme, rate: rate(of: event, from: days, through: hours))
        }
        return EpisodeWeather(
            start: start,
            pressure: level,
            before: before,
            after: after,
            hoursAfterKnown: hoursKnown(after: hour, upTo: EpisodeWeather.hoursAfter),
            low: lowAhead(from: hour)
        )
    }

    /// What the episodes that started at `starts` had in common.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before the nearest ordinary day is
    ///   found.
    func summary(of starts: [Date], checkedExposures: Int) throws(CancellationError) -> WeatherSummary {
        let hours = starts.compactMap(CaseCrossover.hour(of:))
        let days = Set(starts.flatMap(sameClockHours(before:)))
        var checked = checkedExposures
        var changes: [SharedChange] = []
        for event in HourMatchedEvent.allCases {
            let offsets = 0 ... event.hoursAfter
            guard let rate = rate(of: event, from: days, through: offsets) else { continue }
            checked += 1
            let windows = hours.compactMap { window(of: event, from: $0, through: offsets) }.filter(\.exposed)
            guard Self.isMost(windows.count, of: starts.count), rate.proportion < OrdinaryHours.rareRate else { continue }
            changes.append(SharedChange(event: event, episodes: windows.count, typicalSize: windows.compactMap(\.extreme).median, rate: rate))
        }
        let lows = hours.compactMap(lowAhead(from:)).filter { $0.keptFalling && $0.isSettled }
        let low = sharedLow(of: lows, among: starts.count, lowShared: changes.contains { $0.event == .pressureLow })
        return WeatherSummary(
            episodes: starts.count,
            changes: changes,
            low: low,
            nearMiss: try nearMiss(of: starts, changes: changes, low: low, lowCeiling: lows.map(\.lowLevel).max()),
            checked: checked
        )
    }

    // Only a low that stands out: the lowest of its week, or at the person's own lows, so a pressure
    // drifting down a hectopascal on an ordinary day isn't a finding. Only a settled low: one still
    // falling at the last hour the history holds would read as the lowest of a week whose days after
    // it haven't come.
    /// The low the pressure kept falling to after most of the `episodes`, from `lows`, those after
    /// which it kept falling to a settled low; `nil` when after too few, or when neither most were
    /// the lowest of their week nor the pressure's low was shared.
    private func sharedLow(of lows: [LowAhead], among episodes: Int, lowShared: Bool) -> SharedLow? {
        guard Self.isMost(lows.count, of: episodes) else { return nil }
        let lowestOfWeek = lows.filter(\.isLowestOfWeek).count
        guard Self.isMost(lowestOfWeek, of: episodes) || lowShared,
              let hours = lows.map({ Double($0.hoursToLow) }).median,
              let level = lows.map(\.lowLevel).median else {
            return nil
        }
        return SharedLow(
            episodes: lows.count,
            typicalHours: Int(hours.rounded()),
            typicalLevel: level,
            lowestOfWeek: lowestOfWeek,
            belowTenthPercentile: lows.filter(\.isBelowTenthPercentile).count
        )
    }

    // The most parts of the weather matched whole first, so the day that came closest to the
    // episodes' weather is the one named, and only a day whose words can say what it matched and
    // what it missed: a day that brought the temperature's drop over 3 hours and the humidity's rise
    // over 3 but neither over 6 matched no part whole. Then the most events matched, then the nearest
    // the latest episode, as a day the person remembers.
    /// The ordinary hour nearest the episodes from which the hours after brought some but not all of
    /// `changes` and `low`, the pressure falling at most `lowCeiling` and a steady change more for
    /// the low: of those that matched at least one part of the weather whole (every shared event of
    /// it, and the low for the pressure) and missed another, the one matching the most parts whole,
    /// then the most events; `nil` with fewer than two things shared or no such hour.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before every hour is tried.
    private func nearMiss(of starts: [Date], changes: [SharedChange], low: SharedLow?, lowCeiling: Double?) throws(CancellationError) -> NearMiss? {
        let shared = changes.count + (low == nil ? 0 : 1)
        guard shared >= 2 else { return nil }
        // A candidate reads the windows of the events after it and the low ahead of it, 24 hours at
        // most.
        let candidates = Set(starts.compactMap(CaseCrossover.hour(of:)).flatMap { hour in (hour - OrdinaryHours.lookBack) ..< hour })
            .filter { isOrdinary($0, through: 0 ... LowAhead.hours) && features[$0] != nil }
            .sorted(by: >)
        var best: (rank: (whole: Int, score: Int), miss: NearMiss)?
        for (index, candidate) in candidates.enumerated() {
            if index.isMultiple(of: 256), Task.isCancelled {
                throw CancellationError()
            }
            let matched = changes.map(\.event).filter { event in
                window(of: event, from: candidate, through: 0 ... event.hoursAfter)?.exposed == true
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
                missed: changes.map(\.event).filter { !matched.contains($0) },
                matchedLow: matchedLow,
                low: dayLow,
                fellBefore: (features[candidate]?.weather.twelveHourChange ?? 0) <= -WeatherQuantity.pressure.steadyBelow
            ))
        }
        return best?.miss
    }

    /// Whether each part of the weather `changes` and a shared low name was matched whole by a day
    /// that brought `matched` and, for the low, `matchedLow`: every shared event of it, and the low
    /// for the pressure; the pressure, then the temperature, then the humidity, a part with nothing
    /// shared left out.
    private static func parts(of changes: [SharedChange], matched: [HourMatchedEvent], matchedLow: Bool?) -> [Bool] {
        WeatherQuantity.allCases.compactMap { quantity in
            let events = changes.map(\.event).filter { $0.quantity == quantity }
            let low = quantity == .pressure ? matchedLow : nil
            guard !events.isEmpty || low != nil else { return nil }
            return events.allSatisfy(matched.contains) && low != false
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
    /// of them within a day of an episode.
    private func isOrdinary(_ hour: Int, through offsets: ClosedRange<Int>) -> Bool {
        !offsets.contains { nearEpisodes.contains(hour + $0) }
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

    /// Of `days`, those not within a day of an episode with a change in `quantity` over `span` hours,
    /// and of those, the ones whose change was at least `change` the same way; `nil` with under a
    /// week of them.
    private func rate(of change: Double, of quantity: WeatherQuantity, over span: Int, at days: [Int]) -> BaseRate? {
        let changes = days.filter { isOrdinary($0, through: 0 ... 0) }.compactMap { self.change(of: quantity, over: span, at: $0) }
        guard changes.count >= OrdinaryHours.fewestDays else { return nil }
        let asLarge = changes.filter { change < 0 ? $0 <= change : $0 >= change }
        return BaseRate(ordinaryDays: changes.count, exposedOrdinaryDays: asLarge.count)
    }

    /// Of `days`, those whose hours `offsets` after are all ordinary and have an answer for `event`,
    /// and of those, the ones it came in; `nil` with under a week of them.
    private func rate(of event: HourMatchedEvent, from days: some Collection<Int>, through offsets: ClosedRange<Int>) -> BaseRate? {
        let windows = days.filter { isOrdinary($0, through: offsets) }.compactMap { window(of: event, from: $0, through: offsets) }
        guard windows.count >= OrdinaryHours.fewestDays else { return nil }
        return BaseRate(ordinaryDays: windows.count, exposedOrdinaryDays: windows.filter(\.exposed).count)
    }

    /// Whether `event` came at the hours `offsets` after `hour`, and its largest measure there; `nil`
    /// when no hour of them has an answer.
    private func window(of event: HourMatchedEvent, from hour: Int, through offsets: ClosedRange<Int>) -> EventWindow? {
        var answered = false
        var exposed = false
        var extreme: Double?
        for offset in offsets {
            guard let features = features[hour + offset],
                  let present = event.isPresent(in: features, tenthPercentile: tenthPercentile) else {
                continue
            }
            answered = true
            guard present else { continue }
            exposed = true
            if let size = event.size(in: features) {
                extreme = extreme.map { event.isFall ? min($0, size) : max($0, size) } ?? size
            }
        }
        return answered ? EventWindow(exposed: exposed, extreme: extreme) : nil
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

/// Whether an event came in some hours, and its largest measure there.
private struct EventWindow {
    /// Whether it came at one of the hours or more.
    let exposed: Bool
    /// Its largest measure at the hours it came, or `nil` for an event without one.
    let extreme: Double?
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
