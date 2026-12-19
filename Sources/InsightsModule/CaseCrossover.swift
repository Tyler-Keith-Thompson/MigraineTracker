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
/// of the start of any episode of the kind, as the hours around an episode aren't ordinary ones; and,
/// for each event, when either hour has no answer for it, as when it has no training example, being
/// in the future or before the history.
struct CaseCrossover {
    // Four weeks each way: enough controls to compare with, close enough that the season and the
    // person's habits hold.
    /// How many weeks before and after an episode each pair of its controls falls.
    static let controlWeeks = [1, 2, 3, 4]
    /// How close to an episode's start a control may not be: a day.
    static let exclusion: TimeInterval = 24 * 60 * 60

    /// Each episode's hour and its pairs of control hours, as whole hours of UTC since 1970.
    private let episodes: [(episode: Int?, pairs: [ControlPair])]
    /// The features of each hour with a training example.
    private let features: [Int: TrainingExample.Features]

    /// The design for episodes that started at `starts`, read from `examples` in `calendar`.
    ///
    /// - Complexity: O(*e* + *n*²) for *e* examples and *n* episodes.
    init(examples: some Sequence<TrainingExample>, starts: [Date], calendar: Calendar) {
        features = Dictionary(
            examples.compactMap { example in Self.hour(of: example.hour).map { ($0, example.features) } },
            uniquingKeysWith: { first, _ in first }
        )
        episodes = starts.map { start in
            func control(_ weeks: Int) -> Int? {
                guard let control = calendar.date(byAdding: .day, value: 7 * weeks, to: start),
                      !starts.contains(where: { abs($0.timeIntervalSince(control)) < Self.exclusion }) else {
                    return nil
                }
                return Self.hour(of: control)
            }
            let pairs = Self.controlWeeks.compactMap { weeks -> ControlPair? in
                guard let before = control(-weeks), let after = control(weeks) else { return nil }
                return ControlPair(before: before, after: after)
            }
            return (Self.hour(of: start), pairs)
        }
    }

    /// How many episodes the design can use: those with a training example at their hour and at
    /// both hours of a pair of controls.
    var usableEpisodes: Int {
        episodes.filter { episode in
            guard let hour = episode.episode, features[hour] != nil else { return false }
            return episode.pairs.contains { features[$0.before] != nil && features[$0.after] != nil }
        }.count
    }

    /// The matched set of each episode with an answer for `exposure`, and a pair of controls with
    /// one at both hours.
    func sets(for exposure: Exposure) -> [MatchedSet] {
        episodes.compactMap { episode -> MatchedSet? in
            guard let hour = episode.episode, let caseExposed = features[hour].flatMap(exposure.isPresent) else {
                return nil
            }
            let controls = episode.pairs.flatMap { pair -> [Bool] in
                guard let before = features[pair.before].flatMap(exposure.isPresent),
                      let after = features[pair.after].flatMap(exposure.isPresent) else {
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
    private static func hour(of date: Date) -> Int? {
        Int(exactly: (date.timeIntervalSince1970 / 3_600).rounded(.down))
    }
}

/// The two control hours of one week's distance from an episode, as whole hours of UTC since 1970.
private struct ControlPair {
    /// The hour that many weeks before the episode.
    let before: Int
    /// The hour that many weeks after it.
    let after: Int
}
