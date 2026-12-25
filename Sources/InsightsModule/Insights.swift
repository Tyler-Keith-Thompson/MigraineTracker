import Foundation
import MigraineLog
import TrainingSetModule

/// What tended to come before the episodes of one kind of pain: the events that came before them
/// more often than before ordinary hours, and how often the person noted each trigger before them.
///
/// **The design** is a symmetric bidirectional case-crossover: each episode is compared with the
/// same hour of the same weekday in pairs of weeks, 1 to 4 weeks before it and as many after, so the
/// person, the season, the weekday and the time of day are held equal, a trend over the weeks around
/// it cancels, and only what came before differs. For each ``Exposure``, the episodes with an answer
/// for it and a pair of controls with one make matched sets, whose ``ConditionalOddsRatio`` says how
/// much more often it came before episodes. An event with no such set isn't checked, so the Health
/// events (``Exposure/Source/health``) count only once the person shares the data they read. A flow
/// day and a positive ovulation test are compared with the weeks 1 to 3 either side alone: 4 weeks
/// from one is about the next cycle's, which would hide a pattern that follows the cycle.
///
/// **The patterns** are the events checked whose exact one-sided p-value passes the
/// Benjamini-Hochberg procedure at a false discovery rate of 10% (``falseDiscoveryRate``) over every
/// event checked, strongest first: by how sure each is (``Certainty``), then by the interval's lower
/// end, then, on a tie, the order of `Exposure.allCases`.
///
/// **Too few episodes.** Only the episodes the design can use count: those with a training example
/// at their hour and at both hours of a pair of controls, which leaves out an episode older than the
/// examples, one with no data around it, and one too recent for a week after it to have passed.
/// Below ``episodesNeeded`` of those no event is checked, and the search says where the episodes
/// stand (``EpisodeCounts``): how many can be used, when each waiting for the week after it can be,
/// how many have no weather at their hour, how many can never be compared (most because other
/// episodes came within a day of their controls, or their weeks before came before the person began
/// logging), and how many more to log. An episode or a week
/// after it later than the latest example waits for the history to reach it rather than counting
/// as without weather or never comparable.
///
/// **The early look** comes from the first episode: what came before the latest episodes that is
/// rare on the person's ordinary days, one sign an event with how many of them it came before
/// (``EarlyLook``). While too few can be used, every episode can be looked at; from then, only those
/// still waiting for the week after them. The latest ``earlyLookEpisodes`` with the weather at their
/// hour are looked at together, an episode within a day of a later one looked at
/// passed over, as its hours before it are mostly the later one's too.
///
/// **The weather around them** (``WeatherAround``) reads each of those episodes as a person would
/// tell it: the pressure at the logged hour, how the pressure changed over the 12 hours before and
/// after it and the temperature and the humidity over the 6 before (``QuantityChange``), and where
/// the pressure went in the 24 hours after, as the time logged is only roughly when the pain began.
/// Over them all it says what they had in common (``WeatherSummary``): each change of the pressure,
/// the temperature and the humidity that went its way by a notable amount from the logged hour
/// through 8 hours after around most of them, rare or not, how often the person's ordinary days at
/// the same clock hour did as much, so the day's own rhythm reads as such, where the pressure kept
/// falling to, and the nearest ordinary day that matched in part. No hour before the person began
/// logging (``loggingStart(of:)``) is ordinary.
///
/// **The Health data around them** (``EpisodeHealth``): for each of those episodes whose entry noted
/// stress or poor sleep, the Health figures before it that bear on what was noted, from the example
/// at its hour, beside the person's usual where there is one.
///
/// **The triggers noted** are counted plainly, with no statistic: how many episodes the person noted
/// each before, most first, then in the order of `Trigger.allCases`, the ones they
/// named last, a name counted once whatever its case.
///
/// Nothing here reads a clock, a store or the network: the same examples, episodes, calendar and
/// moment give the same insights.
///
/// ```swift
/// let insights = try Insights(examples: trainingSet.examples, episodes: migraines, calendar: .current, now: .now)
/// // insights.search == .checked(count: 19, patterns: [...])
/// ```
public struct Insights: Hashable, Sendable {
    /// The episodes of a kind needed before its patterns are looked for: 5.
    public static let episodesNeeded = 5
    /// The share of the patterns shown that may be chance, on average: 10%.
    public static let falseDiscoveryRate = 0.10
    /// The most episodes an early look looks at: 3.
    public static let earlyLookEpisodes = 3

    /// How many episodes of the kind are logged, whether the design can use them or not.
    public let episodes: Int
    /// The patterns found, or where the episodes stand while too few can be used to look.
    public let search: PatternSearch
    /// What came before the latest episodes the patterns don't yet cover, or `nil` when none can be
    /// looked at.
    public let earlyLook: EarlyLook?
    /// The weather around the episodes the early look looks at, against the person's ordinary days at
    /// the same clock hour, and what they had in common; `nil` without an early look.
    public let weatherAround: WeatherAround?
    /// The Health figures before each episode of ``weatherAround`` whose entry noted stress or poor
    /// sleep, by its start; an episode with none of the figures left out.
    public let episodeHealth: [Date: EpisodeHealth]
    /// How many episodes the person noted each trigger before, most first; none noted, none listed.
    public let triggers: [TriggerCount]

    /// The insights of `episodes`, all of one kind, from the hours of `examples`.
    ///
    /// - Parameters:
    ///   - examples: The training examples of the hours the episodes and their controls fall in, in
    ///     any order; their labels are ignored.
    ///   - episodes: Every logged episode of one kind of pain.
    ///   - calendar: The person's calendar, whose weeks the controls are matched by.
    ///   - now: The moment the insights are worked out at, which says which episodes still wait for
    ///     the week after them.
    ///   - loggingStart: When the person began logging, the start of their earliest entry of any
    ///     kind (``loggingStart(of:)``), before which no hour is ordinary; `nil` when every hour of
    ///     the history may be.
    /// - Throws: `CancellationError` when the task is cancelled before every event is checked or
    ///   the early look taken.
    /// - Complexity: O(*e* + *n*² + *x*·*n*² + *x*·*h*·*k*) for *e* examples, *n* episodes, the *x*
    ///   events checked, the *h* hours an early look reads back and the *k* episodes tried for it.
    public init(
        examples: some Sequence<TrainingExample>,
        episodes: [MigraineEntry],
        calendar: Calendar,
        now: Date,
        loggingStart: Date? = nil
    ) throws(CancellationError) {
        self.episodes = episodes.count
        triggers = Self.counts(of: episodes)
        let starts = episodes.map(\.start)
        let design = CaseCrossover(examples: examples, starts: starts, calendar: calendar, loggingStart: loggingStart)
        let statuses = design.statuses(at: now)
        let counts = EpisodeCounts(statuses: statuses)
        let enough = counts.usable >= Self.episodesNeeded
        let looked = zip(starts, statuses).filter { !enough || $0.1.isAwaiting }.map(\.0)
        let ordinary = OrdinaryHours(features: design.features, starts: starts, calendar: calendar, loggingStart: loggingStart)
        let look = try Self.earlyLook(at: looked, in: ordinary)
        earlyLook = look
        weatherAround = try look.map { look throws(CancellationError) in
            try HourMatching(features: design.features, starts: starts, calendar: calendar, loggingStart: loggingStart)
                .around(look.starts, checkedExposures: ordinary.baseRates(before: look.starts).count)
        }
        episodeHealth = Self.health(around: weatherAround?.episodes.map(\.start) ?? [], of: episodes, features: design.features)
        guard enough else {
            search = .needsMoreEpisodes(counts)
            return
        }
        var checked: [Pattern] = []
        for exposure in Exposure.allCases {
            if Task.isCancelled {
                throw CancellationError()
            }
            let sets = design.sets(for: exposure)
            guard !sets.isEmpty else { continue }
            checked.append(Pattern(exposure: exposure, sets: sets, oddsRatio: try ConditionalOddsRatio(sets: sets)))
        }
        let discoveries = BenjaminiHochberg.discoveries(in: checked.map(\.oddsRatio.pValue), rate: Self.falseDiscoveryRate)
        let patterns = zip(checked, discoveries).filter(\.1).map(\.0)
        search = .checked(count: checked.count, patterns: patterns.sorted(by: Pattern.isStronger))
    }

    // An early look is cheap beside the search, but an episode without weather can't be looked at,
    // so the latest are tried in turn until enough can. One within a day of an episode already
    // picked is passed over rather than counted: the same front came before both, and the look
    // would name one event twice ("Before 2 of your 3 latest migraines (Dec 15 and Dec 15)").
    /// The early look at the latest of `starts` that can be looked at, at most
    /// ``earlyLookEpisodes``, none within a day of a later one picked, or `nil` when none can.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before it is taken.
    private static func earlyLook(at starts: [Date], in ordinary: OrdinaryHours) throws(CancellationError) -> EarlyLook? {
        var looked: [Date] = []
        for start in starts.sorted(by: >) where looked.count < earlyLookEpisodes {
            if Task.isCancelled {
                throw CancellationError()
            }
            if !looked.contains(where: { $0.timeIntervalSince(start) < CaseCrossover.exclusion }), ordinary.canLook(at: start) {
                looked.append(start)
            }
        }
        return ordinary.earlyLook(at: looked)
    }

    // Any kind rather than the kind looked at: a headache logged shows the person was logging, so a
    // day after it with no migraine logged is a day without one.
    /// When the person began logging: the start of the earliest of `entries`, of any kind; `nil` with
    /// none.
    ///
    /// - Complexity: O(*n*) for *n* entries.
    public static func loggingStart(of entries: [MigraineEntry]) -> Date? {
        entries.map(\.start).min()
    }

    // Every entry starting at the moment counts, so a migraine logged twice at once keeps what either
    // noted.
    /// The Health figures before each of `starts` whose entries among `episodes` noted stress or poor
    /// sleep, read from the features of its hour.
    private static func health(
        around starts: [Date],
        of episodes: [MigraineEntry],
        features: [Int: TrainingExample.Features]
    ) -> [Date: EpisodeHealth] {
        var health: [Date: EpisodeHealth] = [:]
        for start in starts {
            let noted = episodes.filter { $0.start == start }.reduce(into: Set<Trigger>()) { $0.formUnion($1.triggers.common) }
            guard let hour = CaseCrossover.hour(of: start), let example = features[hour] else { continue }
            health[start] = EpisodeHealth(noted: noted, health: example.health)
        }
        return health
    }

    /// How many of `episodes` the person noted each trigger before.
    private static func counts(of episodes: [MigraineEntry]) -> [TriggerCount] {
        let listed = Trigger.allCases.map { trigger in
            TriggerCount(trigger: .listed(trigger), episodes: episodes.filter { $0.triggers.common.contains(trigger) }.count)
        }
        // Keyed by the name folded, so "Hunger" and "hunger" count as one, under the spelling noted
        // first.
        var named: [String: TriggerCount] = [:]
        var order: [String] = []
        for name in episodes.compactMap(\.triggers.other) {
            let key = name.description.folding(options: .caseInsensitive, locale: nil)
            if let count = named[key] {
                named[key] = TriggerCount(trigger: count.trigger, episodes: count.episodes + 1)
            } else {
                named[key] = TriggerCount(trigger: .named(name), episodes: 1)
                order.append(key)
            }
        }
        let all = listed.filter { $0.episodes > 0 } + order.compactMap { named[$0] }
        // Equal counts keep the order above.
        return all.enumerated()
            .sorted { first, second in
                first.element.episodes == second.element.episodes
                    ? first.offset < second.offset
                    : first.element.episodes > second.element.episodes
            }
            .map(\.element)
    }
}

extension Pattern {
    /// Whether `first` is the stronger of two patterns: the surer, then the higher lower end of its
    /// interval, then the earlier event.
    fileprivate static func isStronger(_ first: Pattern, than second: Pattern) -> Bool {
        if first.certainty != second.certainty {
            return first.certainty > second.certainty
        }
        if first.oddsRatio.lowerBound != second.oddsRatio.lowerBound {
            return first.oddsRatio.lowerBound > second.oddsRatio.lowerBound
        }
        return first.exposure.order < second.exposure.order
    }
}

extension EpisodeStatus {
    /// Whether the episode waits for the week after it.
    fileprivate var isAwaiting: Bool {
        guard case .awaitingWeekAfter = self else { return false }
        return true
    }
}
