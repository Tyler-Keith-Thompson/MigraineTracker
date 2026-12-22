import Foundation
import TrainingSetModule

// On the same hour of the same weekday rather than the hours just before each episode: controls
// taken just before would share its weather front. In pairs, a week as far before the episode as
// after it, rather than every week with data: an episode compared only with the weeks before it,
// as the latest ones would be until the weeks after them pass, reads any event that grows more
// common week on week as coming before it. A pair's two weeks straddle the episode, so a trend over
// the weeks around it cancels.
/// The matched sets of a symmetric bidirectional case-crossover design: each episode compared with
/// the same hour of the same weekday in pairs of weeks, 1 to 4 weeks before it and as many after.
///
/// An episode's hour is the whole hour of UTC at or before its start, whose features hold only what
/// was known before it began. Its controls are its start moved by 1 to 4 weeks either way in the
/// person's calendar, so a change of daylight saving time keeps the clock's hour, each at its whole
/// hour of UTC in the same way. The weeks are taken in pairs: the week `k` before and the week `k`
/// after count together or not at all. A pair is left out when either of its hours is within a day
/// of the start of any episode of the kind, as the hours around an episode aren't ordinary ones; when
/// its week before falls before the person began logging, as no episode logged then doesn't mean none
/// came; and,
/// for each event, when either hour has no answer for it, as when it has no training example, being
/// in the future or before the history, or when its weeks aren't ones the event compares: a flow day
/// and a positive ovulation test compare weeks 1 to 3 alone (``Exposure/controlWeeks``).
struct CaseCrossover {
    // Four weeks each way: enough controls to compare with, close enough that the season and the
    // person's habits hold.
    /// How many weeks before and after an episode each pair of its controls falls.
    static let controlWeeks = [1, 2, 3, 4]
    /// How close to an episode's start a control may not be: a day.
    static let exclusion: TimeInterval = 24 * 60 * 60

    /// Each episode: its start, its hour, and its pairs of control hours.
    private let episodes: [Episode]
    /// The features of each hour with a training example, by whole hours of UTC since 1970.
    let features: [Int: TrainingExample.Features]
    /// The latest hour with a training example, or `nil` with none: the history reaches no further
    /// yet.
    private let latestHour: Int?

    /// The design for episodes that started at `starts`, read from `examples` in `calendar`, no
    /// control before `loggingStart`.
    ///
    /// - Parameters:
    ///   - examples: The training examples, in any order.
    ///   - starts: When every episode of the kind started.
    ///   - calendar: The calendar whose weeks the controls are matched by.
    ///   - loggingStart: When the person began logging, or `nil` when a control may fall anywhere.
    /// - Complexity: O(*e* + *n*²) for *e* examples and *n* episodes.
    init(examples: some Sequence<TrainingExample>, starts: [Date], calendar: Calendar, loggingStart: Date? = nil) {
        features = Dictionary(
            examples.compactMap { example in Self.hour(of: example.hour).map { ($0, example.features) } },
            uniquingKeysWith: { first, _ in first }
        )
        latestHour = features.keys.max()
        episodes = starts.map { start in
            func isNearEpisode(_ control: Date) -> Bool {
                starts.contains(where: { abs($0.timeIntervalSince(control)) < Self.exclusion })
            }
            let weeks = Self.controlWeeks.compactMap { weeks -> ControlWeek? in
                guard let before = calendar.date(byAdding: .day, value: 7 * -weeks, to: start),
                      let after = calendar.date(byAdding: .day, value: 7 * weeks, to: start) else {
                    return nil
                }
                return ControlWeek(weeks: weeks, before: before, after: after)
            }
            let logged = weeks.filter { week in loggingStart.map { week.before >= $0 } ?? true }
            let free = logged.filter { !isNearEpisode($0.before) && !isNearEpisode($0.after) }
            let pairs = free.compactMap { week -> ControlPair? in
                guard let before = Self.hour(of: week.before), let after = Self.hour(of: week.after) else { return nil }
                return ControlPair(weeks: week.weeks, before: before, after: after, afterStart: week.after)
            }
            return Episode(
                hour: Self.hour(of: start),
                pairs: pairs,
                isCrowded: free.count < logged.count,
                predatesLogging: logged.count < weeks.count
            )
        }
    }

    /// How many episodes the design can use: those with a training example at their hour and at
    /// both hours of a pair of controls.
    var usableEpisodes: Int {
        episodes.filter(isUsable).count
    }

    // Read from the data alone, not from `now`: a pair whose hours both hold an example counts
    // whenever it falls, so only the wait for a week after needs the moment. An hour past the latest
    // example waits rather than lacks the weather: the history is filled some time after the hour
    // passes, and an episode shouldn't read as never comparable until the fill reaches it.
    /// Where each episode stands at `now`, in the order of the starts the design was given.
    ///
    /// - Complexity: O(*n*) for *n* episodes.
    func statuses(at now: Date) -> [EpisodeStatus] {
        episodes.map { episode in
            guard let hour = episode.hour, isHeldOrAhead(hour) else { return .withoutWeather }
            if isUsable(episode) {
                return .usable
            }
            if let next = episode.pairs.first(where: { isHeldOrAhead($0.before) && ($0.afterStart > now || isAhead($0.after)) }) {
                return .awaitingWeekAfter(usableFrom: max(next.afterStart, now))
            }
            if episode.isCrowded {
                return .crowded
            }
            return episode.predatesLogging ? .tooSoonAfterLoggingBegan : .incomparable
        }
    }

    // Past the latest hour rather than at or past it: the latest hour holds an example, so either
    // reads every hour without one alike.
    /// Whether `hour` is past the latest hour with a training example, so the history hasn't reached
    /// it yet; never with no examples at all.
    private func isAhead(_ hour: Int) -> Bool {
        latestHour.map { hour > $0 } ?? false
    }

    /// Whether `hour` has a training example or the history hasn't reached it yet.
    private func isHeldOrAhead(_ hour: Int) -> Bool {
        features[hour] != nil || isAhead(hour)
    }

    /// Whether the design can use `episode`: a training example at its hour and at both hours of a
    /// pair of its controls.
    private func isUsable(_ episode: Episode) -> Bool {
        guard let hour = episode.hour, features[hour] != nil else { return false }
        return episode.pairs.contains { features[$0.before] != nil && features[$0.after] != nil }
    }

    /// The matched set of each episode with an answer for `exposure`, and a pair of controls with
    /// one at both hours, of the weeks the event compares (``Exposure/controlWeeks``).
    func sets(for exposure: Exposure) -> [MatchedSet] {
        let features = features
        return sets(weeks: exposure.controlWeeks) { hour in features[hour].flatMap(exposure.isPresent) }
    }

    // An answer for an hour rather than for its features, so an event read over the hours around
    // one (a hunch, over a window) is compared the way one read at the hour is.
    /// The matched set of each episode `answer` answers for at its hour, and a pair of controls of
    /// `weeks` it answers for at both hours.
    ///
    /// - Parameters:
    ///   - weeks: The weeks before and after an episode whose pairs count.
    ///   - answer: Whether the event came before an hour, by whole hours of UTC since 1970, or `nil`
    ///     when nothing says.
    func sets(weeks: [Int], answer: (Int) -> Bool?) -> [MatchedSet] {
        episodes.compactMap { episode -> MatchedSet? in
            guard let hour = episode.hour, let caseExposed = answer(hour) else {
                return nil
            }
            let controls = episode.pairs.filter { weeks.contains($0.weeks) }.flatMap { pair -> [Bool] in
                guard let before = answer(pair.before), let after = answer(pair.after) else {
                    return []
                }
                return [before, after]
            }
            guard !controls.isEmpty else { return nil }
            return MatchedSet(caseExposed: caseExposed, controls: controls.count, exposedControls: controls.filter { $0 }.count)
        }
    }

    /// The whole hour of UTC at or before `date`, counted from 1970, or `nil` for a date no hour
    /// holds.
    static func hour(of date: Date) -> Int? {
        Int(exactly: (date.timeIntervalSince1970 / 3_600).rounded(.down))
    }
}

/// One episode as the design reads it.
private struct Episode {
    /// The whole hour of UTC at or before its start, or `nil` for a start no hour holds.
    let hour: Int?
    /// Its pairs of control hours, nearest weeks first, neither within a day of an episode.
    let pairs: [ControlPair]
    /// Whether a pair of its control hours was left out for falling within a day of an episode.
    let isCrowded: Bool
    /// Whether a pair of its control hours was left out for its week before falling before the
    /// person began logging.
    let predatesLogging: Bool
}

/// The two control moments of one week's distance from an episode: its start moved that many weeks
/// before and after it.
private struct ControlWeek {
    /// How many weeks before and after the episode.
    let weeks: Int
    /// The start moved that many weeks before.
    let before: Date
    /// The start moved that many weeks after.
    let after: Date
}

/// The two control hours of one week's distance from an episode, as whole hours of UTC since 1970.
private struct ControlPair {
    /// How many weeks before and after the episode its hours fall.
    let weeks: Int
    /// The hour that many weeks before the episode.
    let before: Int
    /// The hour that many weeks after it.
    let after: Int
    /// The moment the episode's start is moved to that many weeks after it, from which its hour has
    /// begun.
    let afterStart: Date
}

/// Where one episode stands in the design.
enum EpisodeStatus: Hashable, Sendable {
    /// A training example at its hour and at both hours of a pair of its controls.
    case usable
    /// A training example at its hour, or an hour the history hasn't reached yet, and a pair whose
    /// week before holds one or isn't reached yet either and whose week after is still to come or
    /// not yet in the history: usable from the moment given (`now` at the earliest), once the
    /// weather of those hours is in.
    case awaitingWeekAfter(usableFrom: Date)
    /// No training example at its hour, though the history reaches past it.
    case withoutWeather
    /// A training example at its hour, but no pair it could ever be compared with, and another
    /// episode within a day of the hours of one pair or more.
    case crowded
    /// A training example at its hour, but no pair it could ever be compared with, no other episode
    /// near its controls, and the week before of one pair or more before the person began logging.
    case tooSoonAfterLoggingBegan
    /// A training example at its hour, but no pair it could ever be compared with, and no other
    /// episode near its controls: the weeks around it hold no weather.
    case incomparable
}
