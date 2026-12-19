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
/// much more often it came before episodes. An event with no such set isn't checked.
///
/// **The patterns** are the events checked whose exact one-sided p-value passes the
/// Benjamini-Hochberg procedure at a false discovery rate of 10% (``falseDiscoveryRate``) over every
/// event checked, strongest first: by how sure each is (``Certainty``), then by the interval's lower
/// end, then, on a tie, the order of `Exposure.allCases`.
///
/// **Too few episodes.** Only the episodes the design can use count: those with a training example
/// at their hour and at both hours of a pair of controls, which leaves out an episode older than the
/// examples, one with no data around it, and one too recent for a week after it to have passed.
/// Below ``episodesNeeded`` of those no event is checked, and the search says how many more are
/// needed.
///
/// **The triggers noted** are counted plainly, with no statistic: how many episodes the person noted
/// each before, most first, then in the order of `Trigger.allCases`, the ones they
/// named last, a name counted once whatever its case.
///
/// Nothing here reads a clock, a store or the network: the same examples, episodes and calendar give
/// the same insights.
///
/// ```swift
/// let insights = try Insights(examples: trainingSet.examples, episodes: migraines, calendar: .current)
/// // insights.search == .checked(count: 19, patterns: [...])
/// ```
public struct Insights: Hashable, Sendable {
    /// The episodes of a kind needed before its patterns are looked for: 5.
    public static let episodesNeeded = 5
    /// The share of the patterns shown that may be chance, on average: 10%.
    public static let falseDiscoveryRate = 0.10

    /// How many episodes of the kind are logged, whether the design can use them or not.
    public let episodes: Int
    /// The patterns found, or how many more episodes are needed to look.
    public let search: PatternSearch
    /// How many episodes the person noted each trigger before, most first; none noted, none listed.
    public let triggers: [TriggerCount]

    /// The insights of `episodes`, all of one kind, from the hours of `examples`.
    ///
    /// - Parameters:
    ///   - examples: The training examples of the hours the episodes and their controls fall in, in
    ///     any order; their labels are ignored.
    ///   - episodes: Every logged episode of one kind of pain.
    ///   - calendar: The person's calendar, whose weeks the controls are matched by.
    /// - Throws: `CancellationError` when the task is cancelled before every event is checked.
    /// - Complexity: O(*e* + *n*² + *x*·*n*²) for *e* examples, *n* episodes and the *x* events
    ///   checked.
    public init(examples: some Sequence<TrainingExample>, episodes: [MigraineEntry], calendar: Calendar) throws(CancellationError) {
        self.episodes = episodes.count
        triggers = Self.counts(of: episodes)
        let design = CaseCrossover(examples: examples, starts: episodes.map(\.start), calendar: calendar)
        let usable = design.usableEpisodes
        guard usable >= Self.episodesNeeded else {
            search = .needsMoreEpisodes(Self.episodesNeeded - usable)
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

extension Exposure {
    /// Where the event stands in `allCases`.
    fileprivate var order: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}
