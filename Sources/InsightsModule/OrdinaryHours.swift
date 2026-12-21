import Foundation
import TrainingSetModule

// The 90 days before each episode rather than its controls a week either side: one episode has at
// most eight control hours, too few to say how rare an event is, while three months of days say it
// well enough and still hold the season. Before the episodes alone, so a look never waits for the
// days after them. Hours within a day of any episode are left out, as the case-crossover's controls
// are, so the weather front around one episode doesn't count as ordinary. Over several episodes the
// windows are pooled as a set of hours, so an hour in two windows counts once rather than weighing
// twice in the rate. Hours before the person began logging are left out too: no episode logged then
// doesn't mean none came. Counted in days, as the screen says it, rather than hours: an event such as a
// fall over a day stands at many hours of the day it comes, so a share of hours would say neither
// how often a day brings it nor anything a person pictures.
/// The person's ordinary hours: the hours of the history no episode of the kind is within a day
/// of, and how often each event came before the days they fall in, of the 90 days before some
/// episodes.
struct OrdinaryHours {
    /// How far before an episode its ordinary hours are read: 90 days, in hours.
    static let lookBack = 90 * 24
    // A week of days: fewer would let one or two say "1 in 2" or "never".
    /// The fewest ordinary days with an answer for an event that say how rare it is: 7.
    static let fewestDays = 7
    /// The share of ordinary days under which an event counts as rare: a quarter.
    static let rareRate = 0.25
    /// The most signs a look shows: 3.
    static let signsShown = 3

    /// The features of each hour with a training example, by whole hours of UTC since 1970.
    private let features: [Int: TrainingExample.Features]
    /// The hours within a day of an episode's start.
    private let nearEpisodes: Set<Int>
    /// The first whole hour of UTC at or after the moment the person began logging.
    private let firstLoggedHour: Int
    /// The calendar whose days the ordinary hours are counted in.
    private let calendar: Calendar

    /// The ordinary hours of `features` for episodes that started at `starts`, counted in the days
    /// of `calendar`, none before `loggingStart`.
    ///
    /// - Parameters:
    ///   - features: The features of each hour, by whole hours of UTC.
    ///   - starts: When every episode of the kind started.
    ///   - calendar: The calendar whose days the ordinary hours are counted in.
    ///   - loggingStart: When the person began logging, or `nil` when every hour of the history may
    ///     be ordinary.
    /// - Complexity: O(*n*) for *n* episodes.
    init(features: [Int: TrainingExample.Features], starts: [Date], calendar: Calendar, loggingStart: Date? = nil) {
        self.features = features
        self.calendar = calendar
        nearEpisodes = Self.hours(near: starts)
        firstLoggedHour = Self.firstHour(atOrAfter: loggingStart)
    }

    /// The first whole hour of UTC, counted from 1970, that begins at or after `moment`; the smallest
    /// hour there is for `nil`, so every hour is at or after it.
    static func firstHour(atOrAfter moment: Date?) -> Int {
        guard let moment, let hour = Int(exactly: (moment.timeIntervalSince1970 / 3_600).rounded(.up)) else { return .min }
        return hour
    }

    /// The whole hours of UTC within a day of any of `starts`.
    ///
    /// - Complexity: O(*n*) for *n* episodes.
    static func hours(near starts: [Date]) -> Set<Int> {
        Set(starts.flatMap { start -> [Int] in
            guard let hour = CaseCrossover.hour(of: start) else { return [] }
            let day = Int(CaseCrossover.exclusion / 3_600)
            return ((hour - day) ... (hour + day)).filter { candidate in
                abs(Double(candidate) * 3_600 - start.timeIntervalSince1970) < CaseCrossover.exclusion
            }
        })
    }

    // The weather at its hour alone, not a week of ordinary days before it: the weather around an
    // episode is worth reading before the person has logged long enough to say how rare it is, as
    // when the first episode logged is one of the latest. Its early signs still need the days.
    /// Whether the episode that started at `start` can be looked at: its hour has a training
    /// example.
    ///
    /// - Complexity: O(1).
    func canLook(at start: Date) -> Bool {
        guard let hour = CaseCrossover.hour(of: start) else { return false }
        return features[hour] != nil
    }

    /// The early look at the episodes that started at `starts`, latest first: each event that came
    /// before one of them or more and is rare on the ordinary days pooled before them, most
    /// episodes first, then rarest, then in the order of `Exposure.allCases`, ``signsShown`` at
    /// most; `nil` with no episodes.
    ///
    /// - Complexity: O(*x*·*h*·*k*) for *x* events, the *h* hours looked back and *k* episodes.
    func earlyLook(at starts: [Date]) -> EarlyLook? {
        guard !starts.isEmpty else { return nil }
        let rates = baseRates(before: starts)
        let atEpisodes = starts.map { start in CaseCrossover.hour(of: start).flatMap { features[$0] } }
        let signs = Exposure.allCases.compactMap { exposure -> EarlySign? in
            guard let rate = rates[exposure], rate.proportion < Self.rareRate else { return nil }
            let before = zip(starts, atEpisodes).filter { $0.1.flatMap(exposure.isPresent) == true }.map(\.0)
            guard !before.isEmpty else { return nil }
            return EarlySign(exposure: exposure, episodeStarts: before, baseRate: rate)
        }
        return EarlyLook(starts: starts, signs: Array(signs.sorted(by: EarlySign.showsFirst).prefix(Self.signsShown)))
    }

    // Each ordinary hour's day is found once, not once an event: the calendar's arithmetic costs
    // more than reading the hour's features.
    /// How often each event came before the ordinary days of the 90 days before the whole hour at or
    /// before each of `starts`: a day, in the calendar, is one holding an ordinary hour of those
    /// windows, each hour counted once however many of them it falls in; it has an answer for an
    /// event when one of those hours does, and the event came before it when it came before one of
    /// them. Every event with an answer on ``fewestDays`` days or more, whether it came before the
    /// episodes or not.
    ///
    /// - Complexity: O(*x*·*h*·*k*) for *x* events, the *h* hours looked back and *k* episodes.
    func baseRates(before starts: [Date]) -> [Exposure: BaseRate] {
        let windows = starts.compactMap(CaseCrossover.hour(of:)).map { hour in (hour - Self.lookBack) ..< hour }
        let ordinary = Set(windows.joined()).compactMap { candidate -> (day: Date, features: TrainingExample.Features)? in
            guard candidate >= firstLoggedHour, !nearEpisodes.contains(candidate), let features = features[candidate] else { return nil }
            return (calendar.startOfDay(for: Date(timeIntervalSince1970: Double(candidate) * 3_600)), features)
        }
        let rates = Exposure.allCases.compactMap { exposure -> (Exposure, BaseRate)? in
            var answers: [Date: Bool] = [:]
            for hour in ordinary {
                guard let present = exposure.isPresent(in: hour.features) else { continue }
                answers[hour.day, default: false] = answers[hour.day, default: false] || present
            }
            guard answers.count >= Self.fewestDays else { return nil }
            return (exposure, BaseRate(ordinaryDays: answers.count, exposedOrdinaryDays: answers.values.filter { $0 }.count))
        }
        return Dictionary(uniqueKeysWithValues: rates)
    }
}

extension EarlySign {
    /// Whether `first` shows before `second`: the one before more episodes, then the lower base
    /// rate, then the earlier event.
    fileprivate static func showsFirst(_ first: EarlySign, than second: EarlySign) -> Bool {
        if first.episodeStarts.count != second.episodeStarts.count {
            return first.episodeStarts.count > second.episodeStarts.count
        }
        if first.baseRate.proportion != second.baseRate.proportion {
            return first.baseRate.proportion < second.baseRate.proportion
        }
        return first.exposure.order < second.exposure.order
    }
}
