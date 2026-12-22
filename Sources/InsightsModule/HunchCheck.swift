import Foundation
import Hunches
import MigraineLog
import TrainingSetModule

// The window the early look and the weather around an episode read, and a day before: the time a
// person logs is only roughly when the pain began, so the hours after it count, and a rule about the
// weather that brought it on (a pressure that fell to a low, a day's drop in temperature) may hold
// some hours before. Each ordinary day reads the same window around the same clock hour, so a rule
// the evening's cooling meets is met as often on ordinary evenings.
// Compared with the person's ordinary days for the counts a person reads, and through the
// case-crossover for how sure it is, as the patterns are: ordinary days alone would read anything
// growing more common week on week as coming before the latest episodes. Rejected: a certainty
// from the counts alone, which has no interval to say how far chance reaches; and the
// Benjamini-Hochberg correction, which a single rule the person wrote down beforehand doesn't need.
/// How a ``/Hunches/Hunch`` the person wrote holds up against their history: before how many of
/// their episodes it held, on how many of their ordinary days, how sure that is, when it last held
/// and when the forecast says it holds next.
///
/// The hunch **holds at an hour** when every one of its conditions does: a condition whose series
/// has no value at the hour doesn't, so an hour the history doesn't hold never counts as one the
/// hunch held at. It **held before an episode** when it held at any hour of the window from
/// ``hoursBefore`` before the episode's hour through ``hoursAfter`` after it. A window **answers**
/// only when its own hour has the weather and every one of the hunch's conditions has a value at
/// ``fewestValuedHours`` of its hours or more, so a window the history barely covers, which has
/// fewer chances to hold, is never compared with one it covers. An episode counts only when its
/// window answers.
///
/// **The ordinary days** are those the early look compares with: the same clock hour on each of the
/// 90 days before each episode counted, in the calendar given, pooled (each counted once), none whose
/// window reaches within a day of an episode or before the person began logging. A day counts when
/// its window answers, and held when the hunch held at an hour of it.
///
/// **How sure** it is comes from the symmetric bidirectional case-crossover the patterns use, each
/// hour's answer read over the same window, so a case or control hour whose window doesn't answer
/// leaves its set or pair out: from ``Insights/episodesNeeded`` episodes with a pair of
/// controls, the ``ConditionalOddsRatio`` and its ``Certainty``; before that, too early to tell.
///
/// Nothing here reads a clock, a store or the network.
///
/// ```swift
/// let check = try HunchCheck(
///     hunch: hunch,
///     examples: trainingSet.examples,
///     forecastHours: trainingSet.forecastHours,
///     entries: log,
///     calendar: .current,
///     now: .now
/// )
/// // "Held before \(check.heldBeforeEpisodes) of \(check.episodes) migraines"
/// ```
public struct HunchCheck: Hashable, Sendable {
    /// How many hours before an episode's hour the window reaches: 24.
    public static let hoursBefore = Int(CaseCrossover.exclusion / 3_600)
    /// How many hours after an episode's hour the window reaches: 8, as for the weather around it.
    public static let hoursAfter = EpisodeWeather.hoursAfter

    /// The episodes of the hunch's kinds counted: those whose window answers, with the weather at
    /// their hour and every condition's values at ``fewestValuedHours`` of its hours or more.
    public let episodes: Int
    /// Of ``episodes``, those the hunch held before.
    public let heldBeforeEpisodes: Int
    /// How often it held on the person's ordinary days, or `nil` with fewer than a week of them whose
    /// window answers.
    public let ordinaryDays: BaseRate?
    /// How much more often it held before episodes than before their controls, or `nil` before
    /// ``Insights/episodesNeeded`` episodes can be compared.
    public let oddsRatio: ConditionalOddsRatio?
    /// How sure that is: ``Certainty/tooEarlyToTell`` while ``oddsRatio`` is `nil`.
    public let certainty: Certainty
    /// The latest hour of the history the hunch held at, or `nil` when it never held.
    public let lastHeld: Date?
    /// The first hour of the forecast, from the hour holding the moment of the check on, the hunch
    /// holds at, or `nil` when it holds at none.
    public let nextHolds: Date?

    /// The window an episode's hunch is read over: ``hoursBefore`` before its hour through
    /// ``hoursAfter`` after.
    static let window = -hoursBefore ... hoursAfter
    /// The fewest hours of a window each of the hunch's conditions needs a value at for the window
    /// to answer: half of its 33, rounded up, 17.
    public static let fewestValuedHours = (window.count + 1) / 2

    /// How `hunch` holds up against the history of `examples` and the episodes among `entries` of
    /// the kinds it is about.
    ///
    /// - Parameters:
    ///   - hunch: The hunch.
    ///   - examples: The training examples of the history, in any order; their labels are ignored.
    ///   - forecastHours: The hours the forecast gives after the history
    ///     (``/TrainingSetModule/TrainingSet/forecastHours``), in any order; none unless given.
    ///   - entries: Every entry of the log, of any kind: those of the hunch's kinds are its episodes,
    ///     and the earliest says when the person began logging (``Insights/loggingStart(of:)``).
    ///   - calendar: The person's calendar, whose clock hours and weeks the ordinary days and the
    ///     controls are matched by.
    ///   - now: The moment of the check, from whose hour the forecast is read.
    /// - Throws: `CancellationError` when the task is cancelled before the check is done.
    /// - Complexity: O(*e* log *e* + *n*·*d*·*w* + *f*) for *e* examples, *n* episodes, the *d* days
    ///   looked back, the *w* hours of a window and *f* forecast hours.
    public init(
        hunch: Hunch,
        examples: some Sequence<TrainingExample>,
        forecastHours: [TrainingSet.ForecastHour] = [],
        entries: [MigraineEntry],
        calendar: Calendar,
        now: Date
    ) throws(CancellationError) {
        let starts = entries.filter(hunch.kinds.includes).map(\.start)
        let loggingStart = Insights.loggingStart(of: entries)
        let design = CaseCrossover(examples: examples, starts: starts, calendar: calendar, loggingStart: loggingStart)
        let history = HunchReading(hunch: hunch, features: design.features)
        let matching = HourMatching(features: design.features, starts: starts, calendar: calendar, loggingStart: loggingStart)

        var counted = 0
        var held = 0
        var days = Set<Int>()
        for start in starts {
            if Task.isCancelled {
                throw CancellationError()
            }
            guard let hour = CaseCrossover.hour(of: start), let answer = history.heldAround(hour) else { continue }
            counted += 1
            held += answer ? 1 : 0
            days.formUnion(matching.sameClockHours(before: start).filter { matching.isOrdinary($0, through: Self.window) })
        }
        episodes = counted
        heldBeforeEpisodes = held
        ordinaryDays = try Self.rate(on: days, of: history)

        let sets = design.sets(weeks: CaseCrossover.controlWeeks, answer: history.heldAround)
        if sets.count >= Insights.episodesNeeded {
            let oddsRatio = try ConditionalOddsRatio(sets: sets)
            self.oddsRatio = oddsRatio
            certainty = Certainty(episodes: sets.count, oddsRatio: oddsRatio)
        } else {
            oddsRatio = nil
            certainty = .tooEarlyToTell
        }

        lastHeld = design.features.keys.sorted(by: >).first { history.holds(at: $0) }.map(Self.date(ofHour:))
        let ahead = HunchReading(hunch: hunch, features: Dictionary(
            forecastHours.compactMap { hour in CaseCrossover.hour(of: hour.hour).map { ($0, hour.features) } },
            uniquingKeysWith: { first, _ in first }
        ))
        let firstHour = CaseCrossover.hour(of: now) ?? .min
        nextHolds = ahead.hours.filter { $0 >= firstHour }.sorted().first { ahead.holds(at: $0) }.map(Self.date(ofHour:))
    }

    /// How often `hunch` held around `days`, or `nil` with fewer than ``OrdinaryHours/fewestDays``
    /// of them answering.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before every day is read.
    private static func rate(on days: Set<Int>, of reading: HunchReading) throws(CancellationError) -> BaseRate? {
        var answered = 0
        var held = 0
        for (index, day) in days.enumerated() {
            if index.isMultiple(of: 256), Task.isCancelled {
                throw CancellationError()
            }
            guard let answer = reading.heldAround(day) else { continue }
            answered += 1
            held += answer ? 1 : 0
        }
        guard answered >= OrdinaryHours.fewestDays else { return nil }
        return BaseRate(ordinaryDays: answered, exposedOrdinaryDays: held)
    }

    /// When the whole hour of UTC `hour` begins.
    private static func date(ofHour hour: Int) -> Date {
        Date(timeIntervalSince1970: Double(hour) * 3_600)
    }
}

/// A hunch read over the features of some hours: the history's, or the forecast's.
private struct HunchReading {
    let hunch: Hunch
    /// The features of each hour, by whole hours of UTC since 1970.
    let features: [Int: TrainingExample.Features]

    /// The hours read, in no set order.
    var hours: Dictionary<Int, TrainingExample.Features>.Keys {
        features.keys
    }

    /// Whether the hunch holds at `hour`: every condition has a value there and holds at it.
    func holds(at hour: Int) -> Bool {
        hunch.conditions.allSatisfy { condition in value(of: condition, at: hour).map(condition.holds(at:)) ?? false }
    }

    // Each condition at half the window's hours rather than any value anywhere in it: a window with
    // one valued hour has one chance to hold where a full one has 33, so comparing the two reads how
    // much was recorded as how often the hunch holds. The barometer records only while Home shows,
    // so its hours cluster around the times the person opens the app, episodes above all, and an
    // episode's full window against its controls' few hours would make any barometer hunch look
    // sure. Rejected: every hour of the window, which a single gap in the fill or a barometer read
    // for most of a day would refuse; and a window weighed by its coverage, which the exact
    // conditional odds ratio can't take.
    /// Whether the hunch held at an hour of the window around `hour`, or `nil` when the hour itself
    /// has no features or a condition has a value at fewer than ``HunchCheck/fewestValuedHours`` of
    /// the window's hours.
    func heldAround(_ hour: Int) -> Bool? {
        guard features[hour] != nil else { return nil }
        let hours = HunchCheck.window.map { hour + $0 }
        guard hunch.conditions.allSatisfy({ covers($0, over: hours) }) else { return nil }
        return hours.contains(where: holds(at:))
    }

    /// Whether `condition` has a value at ``HunchCheck/fewestValuedHours`` of `hours` or more.
    private func covers(_ condition: HunchCondition, over hours: [Int]) -> Bool {
        hours.count { value(of: condition, at: $0) != nil } >= HunchCheck.fewestValuedHours
    }

    /// What `condition` reads at `hour`, in its series' unit, or `nil` when the hour has none.
    func value(of condition: HunchCondition, at hour: Int) -> Double? {
        guard let features = features[hour] else { return nil }
        let measure = condition.measure
        switch condition.series {
        case .weatherPressure:
            return features.weather.value(of: measure)
        case .barometer:
            return features.barometer?.value(of: measure)
        case .temperature:
            return features.conditions.temperature?.value(of: measure)
        case .relativeHumidity:
            return features.conditions.relativeHumidity?.value(of: measure)
        case .usAirQualityIndex:
            return airQualityIndex(measure, at: hour)
        }
    }

    // The air's changes over 3, 6 and 12 hours from its level at each hour, as the training set reads
    // its change over 24: an hour of air always comes with a weather reading, so with an example.
    /// What `measure` reads of the US Air Quality Index at `hour`, or `nil` when the hour has none.
    private func airQualityIndex(_ measure: HunchCondition.Measure, at hour: Int) -> Double? {
        guard let air = features[hour]?.airQuality.usAirQualityIndex else { return nil }
        switch measure {
        case .level:
            return air.level
        case .twentyFourHourChange:
            return air.twentyFourHourChange
        case .threeHourChange, .sixHourChange, .twelveHourChange:
            guard let hours = measure.hours, let then = features[hour - hours]?.airQuality.usAirQualityIndex else { return nil }
            return air.level - then.level
        }
    }
}

extension TrainingExample.SeriesFeatures {
    /// What `measure` reads of the series.
    fileprivate func value(of measure: HunchCondition.Measure) -> Double? {
        switch measure {
        case .level: level
        case .threeHourChange: threeHourChange
        case .sixHourChange: sixHourChange
        case .twelveHourChange: twelveHourChange
        case .twentyFourHourChange: twentyFourHourChange
        }
    }
}

extension TrainingExample.ConditionFeatures {
    /// What `measure` reads of the condition.
    fileprivate func value(of measure: HunchCondition.Measure) -> Double? {
        switch measure {
        case .level: level
        case .threeHourChange: threeHourChange
        case .sixHourChange: sixHourChange
        case .twelveHourChange: twelveHourChange
        case .twentyFourHourChange: twentyFourHourChange
        }
    }
}
