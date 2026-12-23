import Foundation
import TrainingSetModule

// A few lines of InsightsModule's hour matching (HourMatching, OrdinaryHours) are written again
// here rather than shared: the same clock hour moved a day at a time in the person's calendar, and a
// day left out when it comes near an episode. That module sits above the log and
// builds for the iPhone alone, while this one builds for the watch too, and moving those lines into
// TrainingSetModule would tie the insights' tested rules to this one's. A few lines cost less.
//
// Ordinary days on both sides of the episode, back 90 days and forward to the day before now,
// rather than before it alone: a person who began logging a week ago has only days after their
// first migraine, and every one of them is a day they would have logged one.
//
// A day is ordinary by its own hour alone, more than a day from every episode, its window free to
// overlap one, unlike Insights' windows, which must be wholly clear: with a migraine every two or
// three days no window of two days is, and a person with frequent migraines would never get a
// comparison however long they logged. The day's hour itself still keeps a day from each episode,
// so neither an episode's own day nor the day either side of it counts as ordinary. Rejected:
// dropping the rule (the episodes' own days would be the ordinary ones), and only saying why there
// is no comparison (the person who needs it most would never get one).
/// Whether the weather around now looks like the weather around the person's episodes of one kind,
/// more than their ordinary days at the same hour do.
///
/// **The window** of an hour is the weather's pressure, temperature and relative humidity over the
/// day before it and the day after (``WindowFeature``): its changes over the last 3, 6, 12 and 24
/// hours, over the next 6, 12 and 24, and the pressure's low of the next 24 hours. Now's comes from
/// the history and the forecast; an episode's from the history around the hour it started in.
///
/// **Ordinary days** of an episode are the same clock hour, in the calendar given, on each of the
/// 90 days before it and the days after it, more than a day from every episode's start, whose whole
/// window (the day before and after it) the history holds as a day the person was logging: none of
/// it before the logging's start or after now. The window may overlap an episode. Each feature is
/// standardised by its spread over them.
///
/// **A match** is an episode whose window is closer to now's, by the root mean square of the
/// standardised differences over the features now's window, the episode's and the ordinary days'
/// spread all hold, than all but a small share of its ordinary days are, each day's distance taken
/// over those same features (a day missing one isn't compared): fewer than 5% of them, divided by
/// the number of episodes compared, are as close, so with one episode fewer than one in twenty, and
/// with ten fewer than one in two hundred. An episode with fewer than ``fewestOrdinaryDays``
/// ordinary days with a distance can't be compared; with none that can, the match is
/// ``tooCloseTogether`` when, after ``crowdedLoggingDays`` of logging, no episode has
/// ``fewestOrdinaryDays`` ordinary days at all, and ``cannotCompareYet`` otherwise.
///
/// **What drove a match**: each feature both windows hold that stands at least one deviation from
/// the ordinary days' mean the same way in both, within one deviation of each other, by how far the
/// nearer of the two stands out, at most ``driversShown``.
public enum MigraineMatch: Hashable, Sendable {
    /// No episode has enough ordinary days since the person began logging to compare with now.
    case cannotCompareYet
    /// No episode has enough ordinary days to compare with now, because the episodes come too close
    /// together: after ``crowdedLoggingDays`` days of logging, every episode has fewer than
    /// ``fewestOrdinaryDays`` days more than a day from all of them, whatever the history holds, so
    /// logging more of the same won't bring a comparison.
    case tooCloseTogether
    /// The episodes compared, and those that matched.
    case compared(MatchComparison)

    // Three: with fewer, being the nearest of them would happen by chance one time in three or
    // more. The rule below then asks for now to be nearer than every one of the few, and the screen
    // tells how many days it compared with. Rejected: twenty, where under 5% first means anything
    // other than none, which a person a week into logging would wait months for.
    /// The fewest ordinary days with a distance an episode is compared with: 3.
    public static let fewestOrdinaryDays = 3
    // Divided among the episodes compared (Bonferroni): each episode is a chance for now to look
    // close by luck, so with ten of them at 5% each, about two in five ordinary days would match
    // one. Divided, the chance that any matches by luck stays near 5% however many are logged.
    // Rejected: the share per episode as it was (a person with many episodes is told of a match on
    // most days), and the false discovery rate (it asks for a p-value per episode, which a few
    // ordinary days can't give finely enough).
    /// The share of ordinary days at least as close under which now matches some episode: 5%,
    /// divided among the episodes compared.
    public static let closerShare = 0.05
    /// The fewest features two windows must share for a distance: 3.
    public static let fewestSharedFeatures = 3
    /// How far back from an episode its ordinary days reach: 90 days.
    public static let lookBackDays = 90
    /// The most features named as driving a match: 3.
    public static let driversShown = 3
    /// The hours either side of an hour its window reads: 24.
    static let windowHours = 24
    // Two weeks: by then a person with a migraine a week has had days between them, so having none
    // says the episodes are crowded rather than that the logging is young.
    /// The days of logging after which episodes left with too few ordinary days are
    /// ``tooCloseTogether`` rather than waiting on more logging: 14.
    public static let crowdedLoggingDays = 14

    /// The match of the weather around `now` with the windows of the episodes that started at
    /// `episodeStarts`, read from `examples`.
    ///
    /// - Parameters:
    ///   - examples: The person's training examples, holding the hours around the episodes and the
    ///     ordinary days, with what followed them.
    ///   - episodeStarts: When each episode of the kind started, in any order.
    ///   - now: The example of the hour of now, with the forecast's hours after it.
    ///   - loggingStart: When the person began logging: the start of their earliest entry of any kind.
    ///   - calendar: The calendar whose clock hours the ordinary days are matched by.
    /// - Complexity: O(*k* · *d* · *f*) for *k* episodes, the *d* days compared and the *f* features.
    public init(examples: some Sequence<TrainingExample>, episodeStarts: [Date], now: TrainingExample, loggingStart: Date, calendar: Calendar) {
        let windows = Dictionary(examples.map { (Self.hour(of: $0.hour), $0.features) }, uniquingKeysWith: { first, _ in first })
        let rules = OrdinaryDayRules(episodeStarts: episodeStarts, loggingStart: loggingStart, nowHour: Self.hour(of: now.hour))
        let nowValues = WindowFeature.allCases.map { $0.value(in: now.features) }
        let comparisons = episodeStarts.sorted(by: >).compactMap { start -> EpisodeMatch? in
            guard let features = windows[Self.hour(of: start)] else { return nil }
            let days = Self.sameClockHours(around: start, until: now.hour, calendar: calendar)
                .filter(rules.isOrdinary)
                .compactMap { windows[$0] }
                .map { features in WindowFeature.allCases.map { $0.value(in: features) } }
            return EpisodeMatch(start: start, values: WindowFeature.allCases.map { $0.value(in: features) }, now: nowValues, ordinaryDays: days)
        }
        guard !comparisons.isEmpty else {
            // By the rule alone, whatever the history holds: a day without weather may get it from a
            // fill, but a day near an episode stays near it.
            let crowded = !episodeStarts.isEmpty && rules.hasLogged(days: Self.crowdedLoggingDays) && episodeStarts.allSatisfy { start in
                Self.sameClockHours(around: start, until: now.hour, calendar: calendar).filter(rules.isOrdinary).count < Self.fewestOrdinaryDays
            }
            self = crowded ? .tooCloseTogether : .cannotCompareYet
            return
        }
        self = .compared(MatchComparison(episodes: comparisons))
    }

    /// The episodes that matched, closest first, then latest first; none when no episode could be
    /// compared.
    public var matches: [EpisodeMatch] {
        switch self {
        case .cannotCompareYet, .tooCloseTogether: []
        case .compared(let comparison): comparison.matches
        }
    }

    /// The whole hour of UTC at or before `date`, counted from 1970.
    static func hour(of date: Date) -> Int {
        Int((date.timeIntervalSince1970 / 3_600).rounded(.down))
    }

    /// The same clock hour as `start` on each of the ``lookBackDays`` days before it and each day
    /// after it before `now`, in `calendar`, as whole hours of UTC.
    private static func sameClockHours(around start: Date, until now: Date, calendar: Calendar) -> [Int] {
        let daysAfter = max(0, Int((now.timeIntervalSince(start) / 86_400).rounded(.up)))
        return (-lookBackDays ... daysAfter).filter { $0 != 0 }.compactMap { days in
            calendar.date(byAdding: .day, value: days, to: start).map(hour(of:))
        }
    }
}

/// The episodes a ``MigraineMatch`` compared with now, and those that matched.
public struct MatchComparison: Hashable, Sendable {
    /// Every episode compared, latest first, each judged among all of them.
    public let episodes: [EpisodeMatch]

    // From the features compared rather than whether the forecast was read: an episode too recent
    // for the hours after it is compared over the last day alone, and the words then say so.
    /// Whether any episode was compared over a feature of the day ahead (``WindowFeature/isAhead``):
    /// `false` when the forecast couldn't be read, so the comparison read the last day alone.
    public var comparesForecast: Bool {
        episodes.contains { $0.features.contains(where: \.isAhead) }
    }

    /// The episodes that matched, closest first, then latest first.
    public var matches: [EpisodeMatch] {
        episodes.filter(\.isMatch).enumerated().sorted { ($0.element.distance, $0.offset) < ($1.element.distance, $1.offset) }.map(\.element)
    }

    /// The features that drove the most matches, most first, then by their summed agreement, then in
    /// ``WindowFeature``'s order; at most ``MigraineMatch/driversShown``.
    public var drivers: [WindowFeature] {
        let drivers = matches.flatMap(\.drivers)
        let counts = Dictionary(grouping: drivers, by: \.feature)
        return WindowFeature.allCases
            .compactMap { feature in counts[feature].map { (feature, $0.count, $0.map(\.agreement).reduce(0, +)) } }
            .enumerated()
            .sorted { ($1.element.1, $1.element.2, $0.offset) < ($0.element.1, $0.element.2, $1.offset) }
            .prefix(MigraineMatch.driversShown)
            .map(\.element.0)
    }

    /// The comparison of `episodes`, each judged among all of them.
    init(episodes: [EpisodeMatch]) {
        self.episodes = episodes.map { $0.judged(among: episodes.count) }
    }
}

/// How one episode's window compared with now's.
public struct EpisodeMatch: Hashable, Sendable {
    /// When the episode started.
    public let start: Date
    /// The distance between its window and now's: the root mean square of the standardised
    /// differences over ``features``.
    public let distance: Double
    /// The features the distances were taken over: those now's window, the episode's and the
    /// ordinary days' spread all hold, in ``WindowFeature``'s order.
    public let features: [WindowFeature]
    /// How many ordinary days it was compared with: those holding every one of ``features``.
    public let ordinaryDays: Int
    /// How many of them were at least as close to it as now.
    public let closerOrdinaryDays: Int
    /// How many episodes it was compared among, which divide the share of ordinary days a match
    /// allows; 1 until a ``MatchComparison`` judges it among the rest.
    public let episodesCompared: Int
    /// Every feature both windows share, strongest first, whether or not it matched.
    private let candidates: [MatchDriver]

    /// Whether now matched it: under ``MigraineMatch/closerShare`` divided by
    /// ``episodesCompared`` of its ordinary days were as close.
    public var isMatch: Bool {
        Double(closerOrdinaryDays) < MigraineMatch.closerShare / Double(episodesCompared) * Double(ordinaryDays)
    }

    /// The features both windows shared most, most first, at most ``MigraineMatch/driversShown``;
    /// none when it didn't match.
    public var drivers: [MatchDriver] {
        isMatch ? candidates : []
    }

    // Over the features now's window holds alone, and only the days holding them all: a day missing
    // the forecast's hours, or a condition, would otherwise be measured over fewer features than now
    // is, and a distance over fewer features isn't comparable with one over more. Rejected: each
    // day over the features it shares with the episode (the old rule, which a missing forecast
    // turned into a comparison of the last day against whole days).
    /// The comparison of the episode that started at `start`, of window `values`, with `now`, by
    /// `ordinaryDays`, each feature's value in ``WindowFeature``'s order, as the one episode
    /// compared; `nil` when it can't be compared.
    init?(start: Date, values: [Double?], now: [Double?], ordinaryDays days: [[Double?]]) {
        let spreads = values.indices.map { feature in Spread(days.compactMap { $0[feature] }) }
        let shared = values.indices.filter { values[$0] != nil && now[$0] != nil && spreads[$0] != nil }
        guard shared.count >= MigraineMatch.fewestSharedFeatures else { return nil }
        // A day missing a shared feature has no distance, so it isn't compared: every distance here
        // is over the same features as now's.
        let distances = days.compactMap { Self.distance(between: $0, and: values, spreads: spreads, over: shared) }
        guard distances.count >= MigraineMatch.fewestOrdinaryDays,
              let distance = Self.distance(between: now, and: values, spreads: spreads, over: shared) else {
            return nil
        }
        self.start = start
        self.distance = distance
        features = shared.compactMap { WindowFeature.allCases.indices.contains($0) ? WindowFeature.allCases[$0] : nil }
        ordinaryDays = distances.count
        closerOrdinaryDays = distances.filter { $0 <= distance }.count
        episodesCompared = 1
        candidates = Self.strongest(zip(WindowFeature.allCases, values.indices).compactMap { feature, index in
            MatchDriver(feature: feature, now: now[index], episode: values[index], spread: spreads[index])
        })
    }

    private init(_ match: EpisodeMatch, episodesCompared: Int) {
        start = match.start
        distance = match.distance
        features = match.features
        ordinaryDays = match.ordinaryDays
        closerOrdinaryDays = match.closerOrdinaryDays
        self.episodesCompared = episodesCompared
        candidates = match.candidates
    }

    /// The same comparison judged among `count` episodes compared.
    func judged(among count: Int) -> EpisodeMatch {
        EpisodeMatch(self, episodesCompared: max(1, count))
    }

    /// The drivers that agree most, at most ``MigraineMatch/driversShown``, strongest first, ties in
    /// the features' order.
    private static func strongest(_ drivers: [MatchDriver]) -> [MatchDriver] {
        Array(
            drivers.enumerated()
                .sorted { ($1.element.agreement, $0.offset) < ($0.element.agreement, $1.offset) }
                .prefix(MigraineMatch.driversShown)
                .map(\.element)
        )
    }

    /// The root mean square of the standardised differences of `first` and `second` over the
    /// features at `indices`, or `nil` when either lacks one of them.
    static func distance(between first: [Double?], and second: [Double?], spreads: [Spread?], over indices: [Int]) -> Double? {
        var squares = 0.0
        for index in indices {
            guard let one = first[index], let other = second[index], let spread = spreads[index] else { return nil }
            let difference = (one - other) / spread.deviation
            squares += difference * difference
        }
        return indices.isEmpty ? nil : (squares / Double(indices.count)).squareRoot()
    }
}

/// A feature that drove a match: where now and the episode stood against the ordinary days.
public struct MatchDriver: Hashable, Sendable {
    /// The feature.
    public let feature: WindowFeature
    /// Its value now, in its unit.
    public let now: Double
    /// Its value in the episode's window.
    public let episode: Double
    /// How many of the ordinary days' deviations from their mean the nearer of the two stands, the
    /// same way as the other.
    public let agreement: Double

    /// How far one window's value must stand from the ordinary days' mean, and how near the two must
    /// be, in deviations: 1.
    static let threshold = 1.0

    /// The driver of `feature` with `now` and `episode`, by `spread`; `nil` unless both stand at
    /// least ``threshold`` from the mean the same way and within it of each other.
    init?(feature: WindowFeature, now: Double?, episode: Double?, spread: Spread?) {
        guard let now, let episode, let spread else { return nil }
        let nowScore = (now - spread.mean) / spread.deviation
        let episodeScore = (episode - spread.mean) / spread.deviation
        let agreement = min(abs(nowScore), abs(episodeScore))
        // No check of the side: two scores a deviation or more from 0 on opposite sides stand two or
        // more apart, which the nearness check already refuses.
        guard agreement >= Self.threshold, abs(nowScore - episodeScore) <= Self.threshold else {
            return nil
        }
        self.feature = feature
        self.now = now
        self.episode = episode
        self.agreement = agreement
    }
}

/// The mean and the standard deviation of one feature over an episode's ordinary days.
struct Spread: Hashable, Sendable {
    /// The mean.
    let mean: Double
    /// The population's standard deviation, above 0.
    let deviation: Double

    // The same relative floor as the scaler's (StandardScaler.smallestDeviation): a feature that
    // only rounding moves can't standardise anything.
    /// The spread of `values`, or `nil` with fewer than ``MigraineMatch/fewestOrdinaryDays`` of them
    /// or no spread among them.
    init?(_ values: [Double]) {
        guard values.count >= MigraineMatch.fewestOrdinaryDays else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let deviation = (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)).squareRoot()
        guard deviation >= StandardScaler.smallestDeviation(around: mean) else { return nil }
        self.mean = mean
        self.deviation = deviation
    }
}

/// Which of an episode's same clock hours are ordinary days.
private struct OrdinaryDayRules {
    /// The episodes' starts, in seconds since 1970.
    let starts: [TimeInterval]
    /// The first whole hour a window may read: the hour holding the logging's start, or the next
    /// when it starts within an hour.
    let firstHour: Int
    /// The hour of now, the last a window may read.
    let nowHour: Int

    init(episodeStarts: [Date], loggingStart: Date, nowHour: Int) {
        starts = episodeStarts.map(\.timeIntervalSince1970)
        firstHour = Int((loggingStart.timeIntervalSince1970 / 3_600).rounded(.up))
        self.nowHour = nowHour
    }

    /// Whether the day at `hour` is ordinary: its window, the day before and after it, wholly from
    /// the logging's start to now, and its hour more than a day from every episode's start.
    func isOrdinary(_ hour: Int) -> Bool {
        let first = hour - MigraineMatch.windowHours
        let last = hour + MigraineMatch.windowHours
        guard first >= firstHour, last <= nowHour else { return false }
        let moment = Double(hour) * 3_600
        return starts.allSatisfy { abs($0 - moment) > 86_400 }
    }

    /// Whether the person has been logging for `days` days or more by the hour of now.
    func hasLogged(days: Int) -> Bool {
        nowHour - firstHour >= days * 24
    }
}
