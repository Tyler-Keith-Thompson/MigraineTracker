import Foundation

/// Where a kind's episodes stand while too few can be compared with ordinary days to look for
/// patterns: how many can, how many wait for the weeks after them, how many have no weather at their
/// hour, and how many can never be compared.
///
/// An episode is compared with the same hour in the weeks before and after it, so even with the
/// weather at its hour it can be used only once one of those weeks after it has passed, and never
/// when other episodes fall within a day of those hours or the weather around it is missing.
public struct EpisodeCounts: Hashable, Sendable {
    /// The episodes the design can use now.
    public let usable: Int
    /// The moment each episode waiting for a week after it can be used from, earliest first.
    public let awaitingWeekAfter: [Date]
    /// The episodes with no weather at the hour they started.
    public let withoutWeather: Int
    /// The episodes with the weather at their hour that can never be compared with ordinary days.
    public let incomparable: Int
    /// Of ``incomparable``, those another episode came within a day of the same hour a week or more
    /// before or after.
    public let crowded: Int
    /// Of ``incomparable``, those with no other episode near them whose weeks before fell before the
    /// person began logging, so they can't be compared with those weeks.
    public let tooSoonAfterLoggingBegan: Int

    /// The counts as given, the moments sorted earliest first.
    ///
    /// - Parameters:
    ///   - usable: The episodes the design can use now.
    ///   - awaitingWeekAfter: The moment each episode waiting for a week after it can be used from.
    ///   - withoutWeather: The episodes with no weather at the hour they started.
    ///   - incomparable: The episodes with the weather at their hour that can never be compared.
    ///   - crowded: Of those, the ones another episode came too close to.
    ///   - tooSoonAfterLoggingBegan: Of those, the ones whose weeks before came before the person
    ///     began logging.
    public init(usable: Int, awaitingWeekAfter: [Date], withoutWeather: Int, incomparable: Int, crowded: Int, tooSoonAfterLoggingBegan: Int = 0) {
        self.usable = usable
        self.awaitingWeekAfter = awaitingWeekAfter.sorted()
        self.withoutWeather = withoutWeather
        self.incomparable = incomparable
        self.crowded = crowded
        self.tooSoonAfterLoggingBegan = tooSoonAfterLoggingBegan
    }

    /// The counts of episodes whose design statuses are `statuses`.
    init(statuses: [EpisodeStatus]) {
        let crowded = statuses.filter { $0 == .crowded }.count
        let tooSoon = statuses.filter { $0 == .tooSoonAfterLoggingBegan }.count
        self.init(
            usable: statuses.filter { $0 == .usable }.count,
            awaitingWeekAfter: statuses.compactMap(\.usableFrom),
            withoutWeather: statuses.filter { $0 == .withoutWeather }.count,
            incomparable: statuses.filter { $0 == .incomparable }.count + crowded + tooSoon,
            crowded: crowded,
            tooSoonAfterLoggingBegan: tooSoon
        )
    }

    /// How many more episodes the person needs to log before patterns are looked for: those still
    /// needed once every episode waiting for its week after counts, none when they are enough.
    public var moreToLog: Int {
        max(0, Insights.episodesNeeded - usable - awaitingWeekAfter.count)
    }

    /// When patterns can be looked for, once enough episodes are waiting for their week after: the
    /// moment the last of those needed can be used; `nil` while more are needed.
    public var patternsStart: Date? {
        let last = Insights.episodesNeeded - usable - 1
        return awaitingWeekAfter.indices.contains(last) ? awaitingWeekAfter[last] : nil
    }
}

extension EpisodeStatus {
    /// The moment an episode waiting for the week after it can be used from, or `nil` for any other.
    fileprivate var usableFrom: Date? {
        guard case .awaitingWeekAfter(let usableFrom) = self else { return nil }
        return usableFrom
    }
}
