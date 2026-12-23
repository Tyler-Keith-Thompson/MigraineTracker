import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import MigrainePrediction

// The weather of each hour wanders on waves of different lengths, so the same clock hour differs
// from one day to the next; the hour of an episode is a deep front: the pressure falling 12 hPa over
// the day before and 10 more over the day after, into a low, the temperature dropping and the
// humidity rising. Days are whole days of GMT.
@Suite
struct MigraineMatchTests {
    @Test func nowLookingLikeAnEpisodesFrontMatchesItAndNamesWhatDroveIt() throws {
        func features(_ hour: Int, front: Bool) -> TrainingExample.Features {
            let wave = { (length: Double, size: Double) in size * sin(Double(hour) * 2 * Double.pi / length) }
            let fall = front ? -12.0 : 0
            return TrainingExample.Features(
                weather: .init(
                    level: 1_010 + wave(97, 6),
                    rateOfChange: nil,
                    threeHourChange: wave(13, 1) + fall / 4,
                    sixHourChange: wave(17, 2) + fall / 2,
                    twelveHourChange: wave(23, 3) + fall,
                    twentyFourHourChange: wave(29, 4) + fall
                ),
                barometer: nil,
                conditions: .init(
                    temperature: .init(
                        threeHourChange: wave(11, 1),
                        sixHourChange: wave(19, 2) + (front ? -6 : 0),
                        twelveHourChange: wave(31, 3),
                        twentyFourHourChange: wave(37, 3)
                    ),
                    relativeHumidity: .init(
                        threeHourChange: wave(7, 5),
                        sixHourChange: wave(41, 8),
                        twelveHourChange: wave(43, 10),
                        twentyFourHourChange: wave(47, 10)
                    )
                ),
                forecast: .init(
                    pressure: .init(sixHourChange: wave(53, 2), twelveHourChange: wave(59, 3), twentyFourHourChange: wave(61, 4) + (front ? -10 : 0)),
                    pressureLow: .init(change: -abs(wave(67, 4)) + (front ? -10 : 0), hoursToLow: 20)
                )
            )
        }
        let episode = 100 * 24 + 18
        let now = 140 * 24 + 18
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: features(hour, front: hour == episode),
                label: false
            )
        }
        let nowExample = TrainingExample(
            hour: Date(timeIntervalSince1970: Double(now) * 3_600),
            features: features(episode, front: true),
            label: false
        )

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: [Date(timeIntervalSince1970: Double(episode) * 3_600 + 600)],
            now: nowExample,
            loggingStart: Date(timeIntervalSince1970: 0),
            calendar: TrainingSet.gregorianInGMT
        )

        guard case .compared(let comparison) = sut else {
            Issue.record("Expected a comparison, got \(sut)")
            return
        }
        let match = try #require(comparison.matches.first)
        #expect(match.distance == 0)
        #expect(match.closerOrdinaryDays == 0)
        #expect(match.ordinaryDays > 100)
        #expect(match.drivers.count == 3)
        #expect(match.drivers.allSatisfy { $0.agreement >= 1 && $0.now == $0.episode })
        #expect(match.drivers.map(\.agreement) == match.drivers.map(\.agreement).sorted(by: >))
        #expect(comparison.drivers == match.drivers.map(\.feature))
        #expect(comparison.drivers.contains(.pressureChangeLast24Hours) || comparison.drivers.contains(.pressureLowNext24Hours))
    }

    @Test func nowLookingUnlikeAnEpisodeIsComparedAndDoesNotMatch() throws {
        func features(_ hour: Int, front: Bool) -> TrainingExample.Features {
            let wave = { (length: Double, size: Double) in size * sin(Double(hour) * 2 * Double.pi / length) }
            let fall = front ? -12.0 : 0
            return TrainingExample.Features(
                weather: .init(
                    level: 1_010 + wave(97, 6),
                    rateOfChange: nil,
                    threeHourChange: wave(13, 1) + fall / 4,
                    sixHourChange: wave(17, 2) + fall / 2,
                    twelveHourChange: wave(23, 3) + fall,
                    twentyFourHourChange: wave(29, 4) + fall
                ),
                barometer: nil,
                forecast: .init(pressure: .init(
                    sixHourChange: wave(53, 2),
                    twelveHourChange: wave(59, 3),
                    twentyFourHourChange: wave(61, 4) + (front ? -10 : 0)
                ))
            )
        }
        let episode = 100 * 24 + 18
        let now = 140 * 24 + 18
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: features(hour, front: hour == episode),
                label: false
            )
        }
        // Rising where the episode fell.
        let rising = TrainingExample.Features(
            weather: .init(level: 1_020, rateOfChange: nil, threeHourChange: 3, sixHourChange: 6, twelveHourChange: 12, twentyFourHourChange: 12),
            barometer: nil,
            forecast: .init(pressure: .init(sixHourChange: 4, twelveHourChange: 6, twentyFourHourChange: 10))
        )

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: [Date(timeIntervalSince1970: Double(episode) * 3_600)],
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: rising, label: false),
            loggingStart: Date(timeIntervalSince1970: 0),
            calendar: TrainingSet.gregorianInGMT
        )

        guard case .compared(let comparison) = sut else {
            Issue.record("Expected a comparison, got \(sut)")
            return
        }
        let episodeMatch = try #require(comparison.episodes.first)
        #expect(!episodeMatch.isMatch)
        #expect(episodeMatch.drivers.isEmpty)
        #expect(comparison.matches.isEmpty)
        #expect(comparison.drivers.isEmpty)
    }

    // The person began logging 10 days before the episode, and now is 10 days after it. A day's
    // window reads the day before and after it, so of the days before the episode those 2 to 9 days
    // before count (the 10th's window starts before the logging), and of those after, 2 to 9 days
    // after (the 10th's ends after now); the day either side is a day from the episode, not more.
    // Every day before the logging's start, though the history holds its weather, is left out.
    @Test func onlyDaysWhoseWholeWindowIsFromTheLoggingsStartToNowAndWhoseHourIsAwayFromEpisodesAreOrdinary() throws {
        func features(_ hour: Int) -> TrainingExample.Features {
            let wave = { (length: Double, size: Double) in size * sin(Double(hour) * 2 * Double.pi / length) }
            return TrainingExample.Features(
                weather: .init(
                    level: 1_010,
                    rateOfChange: nil,
                    threeHourChange: wave(13, 1),
                    sixHourChange: wave(17, 2),
                    twelveHourChange: wave(23, 3),
                    twentyFourHourChange: wave(29, 4)
                ),
                barometer: nil
            )
        }
        let episode = 100 * 24 + 18
        let now = episode + 10 * 24
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: features(hour),
                label: false
            )
        }
        let expected = 16

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: [Date(timeIntervalSince1970: Double(episode) * 3_600)],
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(now), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(episode - 10 * 24) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        guard case .compared(let comparison) = sut else {
            Issue.record("Expected a comparison, got \(sut)")
            return
        }
        #expect(comparison.episodes.first?.ordinaryDays == expected)
    }

    // A second episode five days and two hours after the first takes away the first's ordinary days
    // 5 and 6 days after it, whose hours come 2 hours before it and 22 hours after. Those 4 and 7
    // days after stay ordinary, 26 and 46 hours from it, though their windows reach it.
    @Test func aDayWhoseHourComesWithinADayOfAnotherEpisodeIsNotOrdinaryThoughItsWindowMayReachOne() throws {
        func features(_ hour: Int) -> TrainingExample.Features {
            let wave = { (length: Double, size: Double) in size * sin(Double(hour) * 2 * Double.pi / length) }
            return TrainingExample.Features(
                weather: .init(
                    level: 1_010,
                    rateOfChange: nil,
                    threeHourChange: wave(13, 1),
                    sixHourChange: wave(17, 2),
                    twelveHourChange: wave(23, 3),
                    twentyFourHourChange: wave(29, 4)
                ),
                barometer: nil
            )
        }
        let first = 100 * 24 + 18
        let second = first + 5 * 24 + 2
        let now = first + 10 * 24
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: features(hour),
                label: false
            )
        }
        let expected = 14

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: [Date(timeIntervalSince1970: Double(first) * 3_600), Date(timeIntervalSince1970: Double(second) * 3_600)],
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(now), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(first - 10 * 24) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        guard case .compared(let comparison) = sut else {
            Issue.record("Expected a comparison, got \(sut)")
            return
        }
        let firstMatch = try #require(comparison.episodes.first { $0.start == Date(timeIntervalSince1970: Double(first) * 3_600) })
        #expect(firstMatch.ordinaryDays == expected)
        #expect(comparison.episodes.map(\.start) == [second, first].map { Date(timeIntervalSince1970: Double($0) * 3_600) })
    }

    // A person a few days into logging: the episode two days after they began and now two days after
    // it leave no day whose whole window is ordinary, so there is nothing to compare with yet.
    @Test func withTooFewOrdinaryDaysSinceTheLoggingsStartTheMatchCannotCompareYet() {
        func features(_ hour: Int) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: 1_010,
                    rateOfChange: nil,
                    threeHourChange: Double(hour % 5),
                    sixHourChange: Double(hour % 7),
                    twelveHourChange: Double(hour % 11),
                    twentyFourHourChange: nil
                ),
                barometer: nil
            )
        }
        let episode = 100 * 24 + 18
        let now = episode + 2 * 24
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: features(hour),
                label: false
            )
        }

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: [Date(timeIntervalSince1970: Double(episode) * 3_600)],
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(episode), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(episode - 2 * 24) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        #expect(sut == .cannotCompareYet)
    }

    @Test func noEpisodesCannotCompare() {
        let now = TrainingExample(
            hour: Date(timeIntervalSince1970: 0),
            features: .init(
                weather: .init(level: 1_010, rateOfChange: 0, threeHourChange: 0, sixHourChange: 0, twelveHourChange: 0, twentyFourHourChange: 0),
                barometer: nil
            ),
            label: false
        )

        let sut = MigraineMatch(examples: [now], episodeStarts: [], now: now, loggingStart: .distantPast, calendar: TrainingSet.gregorianInGMT)

        #expect(sut == .cannotCompareYet)
    }

    // Now holds none of the window's numbers (the history and the forecast give nothing), and an
    // episode whose hour has no example: neither can be compared.
    @Test func withNoNumbersNowOrNoWeatherAtTheEpisodeNothingIsCompared() {
        func features(_ hour: Int) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: 1_010,
                    rateOfChange: nil,
                    threeHourChange: Double(hour % 5),
                    sixHourChange: Double(hour % 7),
                    twelveHourChange: Double(hour % 11),
                    twentyFourHourChange: Double(hour % 13)
                ),
                barometer: nil
            )
        }
        let episode = 100 * 24 + 18
        let now = 140 * 24 + 18
        let examples = (0 ... now).filter { $0 != episode + 24 }.map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: features(hour),
                label: false
            )
        }
        let blank = TrainingExample(
            hour: Date(timeIntervalSince1970: Double(now) * 3_600),
            features: .init(
                weather: .init(
                    level: 1_010,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil
            ),
            label: false
        )
        let full = TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(episode), label: false)

        let blankNow = MigraineMatch(
            examples: examples,
            episodeStarts: [Date(timeIntervalSince1970: Double(episode) * 3_600)],
            now: blank,
            loggingStart: .distantPast,
            calendar: TrainingSet.gregorianInGMT
        )
        let noWeatherAtTheEpisode = MigraineMatch(
            examples: examples,
            episodeStarts: [Date(timeIntervalSince1970: Double(episode + 24) * 3_600)],
            now: full,
            loggingStart: .distantPast,
            calendar: TrainingSet.gregorianInGMT
        )

        #expect(blankNow == .cannotCompareYet)
        #expect(noWeatherAtTheEpisode == .cannotCompareYet)
    }

    // Four features over four ordinary days; the second never varies, so has no spread. An episode
    // holding the first three shares only the first and third with now and the spread: two, too few.
    // One holding the fourth too shares three, each with a deviation of √2.5 over the days, now half
    // a unit from the episode in each: a distance of 0.5 / √2.5 over those three.
    @Test func aComparisonNeedsThreeFeaturesNowTheEpisodeAndTheSpreadAllHold() throws {
        let days: [[Double?]] = [[1, 5, 1, 1], [-1, 5, -1, -1], [2, 5, -2, 2], [-2, 5, 2, -2]]
        let now: [Double?] = [0.5, 0.5, 0.5, 0.5]
        let start = Date(timeIntervalSince1970: 0)
        let expectedDistance = 0.5 / 2.5.squareRoot()
        let expectedFeatures: [WindowFeature] = [.pressureChangeLast3Hours, .pressureChangeLast12Hours, .pressureChangeLast24Hours]

        let twoShared = EpisodeMatch(start: start, values: [0, 0, 0, nil], now: now, ordinaryDays: days)
        let threeShared = try #require(EpisodeMatch(start: start, values: [0, 0, 0, 0], now: now, ordinaryDays: days))

        #expect(twoShared == nil)
        #expect(abs(threeShared.distance - expectedDistance) < 1e-12)
        #expect(threeShared.features == expectedFeatures)
    }

    // A window lacking one of the features asked for has no distance over them.
    @Test func aDistanceIsOverTheFeaturesAskedForAndNeedsThemAll() throws {
        let spreads: [Spread?] = [Spread([0, 2, 4]), Spread([0, 1, 2, 3]), Spread([10, 20, 30])]
        let first: [Double?] = [2, 1.5, nil]
        let second: [Double?] = [4, 1.5, 20]
        // (4 − 2) / √(8/3) and 0, over two.
        let expected = ((2 / (8.0 / 3).squareRoot()) * (2 / (8.0 / 3).squareRoot()) / 2).squareRoot()

        let overTwo = try #require(EpisodeMatch.distance(between: first, and: second, spreads: spreads, over: [0, 1]))
        let overThree = EpisodeMatch.distance(between: first, and: second, spreads: spreads, over: [0, 1, 2])

        #expect(abs(overTwo - expected) < 1e-12)
        #expect(overThree == nil)
    }

    // Now holds four features, the episode and four ordinary days all four, and a fifth day lacks
    // the fourth: measured over the three it shares, its distance wouldn't be the same kind of number
    // as now's over four, so it isn't compared at all.
    @Test func anOrdinaryDayMissingAFeatureNowHoldsIsNotCompared() throws {
        let days: [[Double?]] = [[1, 1, 1, 1], [-1, -1, -1, -1], [2, 2, 2, 2], [-2, -2, -2, -2], [0.1, 0.1, 0.1, nil]]
        let expected = 4

        let actual = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 0), values: [0, 0, 0, 0], now: [3, 3, 3, 3], ordinaryDays: days))

        #expect(actual.ordinaryDays == expected)
    }

    // The forecast couldn't be read, so now holds the last day's three features and not the next 6
    // hours' pressure change. The episode and twenty ordinary days hold all four. The days' first
    // three are ±0.3 or ±3, a deviation of about 2.13, so now, 0.5 from the episode in each, stands
    // about 0.23 from it, and the ten days at ±0.3 about 0.14: nearer, so no match. Measured over all
    // four, each day's ahead change of ±5 from the episode's 0 would have put every day farther than
    // now, and called it a match: a distance over four features set against one over three.
    @Test func withoutTheForecastEveryDistanceIsOverTheLastDayAlone() throws {
        let days: [[Double?]] = (0 ..< 20).map { day in
            let size = day % 4 < 2 ? 0.3 : 3
            let sign: Double = day.isMultiple(of: 2) ? 1 : -1
            return [sign * size, sign * size, sign * size, nil, sign * 5]
        }
        let now: [Double?] = [0.5, 0.5, 0.5, nil, nil]
        let episode: [Double?] = [0, 0, 0, nil, 0]
        let expectedCloser = 10

        let actual = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 0), values: episode, now: now, ordinaryDays: days))

        #expect(actual.closerOrdinaryDays == expectedCloser)
        #expect(!actual.isMatch)
        #expect(!MatchComparison(episodes: [actual]).comparesForecast)
    }

    // The same windows with the forecast read: the ahead change is compared, and says so.
    @Test func aComparisonOverTheDayAheadComparesTheForecast() throws {
        let days: [[Double?]] = (0 ..< 20).map { day in
            let size = day % 4 < 2 ? 0.3 : 3
            let sign: Double = day.isMultiple(of: 2) ? 1 : -1
            return [sign * size, sign * size, sign * size, nil, sign * 5]
        }
        let episode: [Double?] = [0, 0, 0, nil, 0]
        let expectedFeatures: [WindowFeature] = [
            .pressureChangeLast3Hours, .pressureChangeLast6Hours, .pressureChangeLast12Hours, .pressureChangeNext6Hours
        ]

        let actual = try #require(
            EpisodeMatch(start: Date(timeIntervalSince1970: 0), values: episode, now: [0.5, 0.5, 0.5, nil, 0], ordinaryDays: days)
        )

        #expect(actual.features == expectedFeatures)
        #expect(MatchComparison(episodes: [actual]).comparesForecast)
    }

    // One ordinary day in 21 as close as now: under 5% of them, so alone the episode matches. Among
    // ten episodes compared the share is 0.5%, a tenth of a day of 21, so the same day is too many;
    // with no day as close, each of the ten still matches.
    @Test func amongTenEpisodesAOneInTwentyDayNoLongerMatches() throws {
        let start = Date(timeIntervalSince1970: 0)
        let episode: [Double?] = [0, 0, 0]
        let now: [Double?] = [1, 1, 1]
        let farther: [[Double?]] = (1 ..< 21).map { $0.isMultiple(of: 2) ? [3, 3, 3] : [-3, -3, -3] }
        let oneCloser = try #require(EpisodeMatch(start: start, values: episode, now: now, ordinaryDays: [[1, 1, 1]] + farther))
        let noneCloser = try #require(EpisodeMatch(start: start, values: episode, now: now, ordinaryDays: [[3, 3, 3]] + farther))
        let expectedAmongTen = 10

        let alone = MatchComparison(episodes: [oneCloser])
        let amongTen = MatchComparison(episodes: Array(repeating: oneCloser, count: 10))
        let clearAmongTen = MatchComparison(episodes: Array(repeating: noneCloser, count: 10))

        #expect(alone.matches.count == 1)
        #expect(amongTen.matches.isEmpty)
        #expect(amongTen.episodes.allSatisfy { $0.episodesCompared == 10 && $0.drivers.isEmpty })
        #expect(clearAmongTen.matches.count == expectedAmongTen)
    }

    @Test func aSpreadNeedsThreeValues() {
        let expectedDeviation = (2.0 / 3).squareRoot()

        let actual = [Spread([1, 2]), Spread([0, 1, 2])]

        #expect(actual.first == .some(nil))
        #expect(actual.last??.mean == 1)
        #expect(abs((actual.last??.deviation ?? 0) - expectedDeviation) < 1e-15)
    }

    // Over ordinary days with a mean of 0 and a deviation of 1, a number drives a match only when both
    // windows hold it at least a deviation from the mean, on the same side, within a deviation of each
    // other; how far it drives is the nearer one's distance from the mean.
    @Test func aDriverIsANumberBothWindowsHoldFarFromOrdinaryOnTheSameSide() throws {
        let spread = try #require(Spread([-1, 1, -1, 1]))
        let expectedAgreement = 1.5

        let agreeing = MatchDriver(feature: .pressureChangeLast24Hours, now: -2, episode: -1.5, spread: spread)
        let oppositeSides = MatchDriver(feature: .pressureChangeLast24Hours, now: 2, episode: -1.5, spread: spread)
        let oneOrdinary = MatchDriver(feature: .pressureChangeLast24Hours, now: -1.25, episode: -0.5, spread: spread)
        let farApart = MatchDriver(feature: .pressureChangeLast24Hours, now: -3.5, episode: -1.25, spread: spread)
        let missing = MatchDriver(feature: .pressureChangeLast24Hours, now: nil, episode: -1.5, spread: spread)
        let unspread = MatchDriver(feature: .pressureChangeLast24Hours, now: -2, episode: -1.5, spread: nil)

        #expect(agreeing?.agreement == expectedAgreement)
        #expect(oppositeSides == nil)
        #expect(oneOrdinary == nil)
        #expect(farApart == nil)
        #expect(missing == nil)
        #expect(unspread == nil)
    }

    // Every number of the window from its own part of the features, the low's level the pressure now
    // plus its fall to the low.
    @Test func eachWindowFeatureReadsItsOwnNumber() {
        let features = TrainingExample.Features(
            weather: .init(level: 1_000, rateOfChange: nil, threeHourChange: 1, sixHourChange: 2, twelveHourChange: 3, twentyFourHourChange: 4),
            barometer: nil,
            conditions: .init(
                temperature: .init(threeHourChange: 11, sixHourChange: 12, twelveHourChange: 13, twentyFourHourChange: 14),
                relativeHumidity: .init(threeHourChange: 21, sixHourChange: 22, twelveHourChange: 23, twentyFourHourChange: 24)
            ),
            forecast: .init(
                pressure: .init(sixHourChange: 5, twelveHourChange: 6, twentyFourHourChange: 7),
                pressureLow: .init(change: -8, hoursToLow: 3),
                temperature: .init(sixHourChange: 15, twelveHourChange: 16, twentyFourHourChange: 17),
                relativeHumidity: .init(sixHourChange: 25, twelveHourChange: 26, twentyFourHourChange: 27)
            )
        )
        let expected: [Double?] = [1, 2, 3, 4, 5, 6, 7, -8, 992, 11, 12, 13, 14, 15, 16, 17, 21, 22, 23, 24, 25, 26, 27]
        let expectedEmpty = [Double?](repeating: nil, count: WindowFeature.allCases.count)
        let empty = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil
        )

        let actual = WindowFeature.allCases.map { $0.value(in: features) }
        let actualEmpty = WindowFeature.allCases.map { $0.value(in: empty) }

        #expect(actual == expected)
        #expect(actualEmpty == expectedEmpty)
    }

    // Against a naive reference: sorting the ordinary days' distances, now matches when it is
    // nearer than the one that ranks just past 5% of them, the ceiling of a twentieth of their count.
    @Test("An episode matches exactly when now is nearer than the reference's rank of its ordinary days", .tags(.randomized))
    func theMatchIsTheSortedReferencesRank() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let features = 4
            let days = (0 ..< generator.integer(in: 3 ... 60)).map { _ in (0 ..< features).map { _ in Optional(generator.uniform(in: -5 ..< 5)) } }
            let episode = (0 ..< features).map { _ in Optional(generator.uniform(in: -5 ..< 5)) }
            let now = (0 ..< features).map { _ in Optional(generator.uniform(in: -5 ..< 5)) }
            func reference() -> Bool? {
                let spreads = (0 ..< features).map { index -> (mean: Double, deviation: Double) in
                    let values = days.compactMap { $0[index] }
                    let mean = values.reduce(0, +) / Double(values.count)
                    return (mean, (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)).squareRoot())
                }
                func distance(_ window: [Double?]) -> Double {
                    let squares = (0 ..< features).map { index -> Double in
                        let difference = ((window[index] ?? 0) - (episode[index] ?? 0)) / spreads[index].deviation
                        return difference * difference
                    }
                    return (squares.reduce(0, +) / Double(features)).squareRoot()
                }
                let sorted = days.map(distance).sorted()
                let rank = Int((0.05 * Double(sorted.count)).rounded(.up)) - 1
                return distance(now) < sorted[rank]
            }
            let expected = reference()

            let actual = EpisodeMatch(start: Date(timeIntervalSince1970: 0), values: episode, now: now, ordinaryDays: days)?.isMatch

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // Three features over five ordinary days: two hold all three, and each of the other three holds
    // one, so every feature has three values to spread but only two days have a distance. Two are
    // too few to compare with; a sixth day holding all three makes three, enough.
    @Test func anEpisodeWithFewerThanThreeOrdinaryDaysWithADistanceIsNotCompared() {
        let episode: [Double?] = [0, 0, 0]
        let now: [Double?] = [0.5, 0.5, 0.5]
        let days: [[Double?]] = [[1, 1, 1], [-1, -1, -1], [2, nil, nil], [nil, 2, nil], [nil, nil, 2]]
        let start = Date(timeIntervalSince1970: 0)
        let expectedOrdinaryDays = 3

        let twoDays = EpisodeMatch(start: start, values: episode, now: now, ordinaryDays: days)
        let threeDays = EpisodeMatch(start: start, values: episode, now: now, ordinaryDays: days + [[-2, -2, -2]])

        #expect(twoDays == nil)
        #expect(threeDays?.ordinaryDays == expectedOrdinaryDays)
    }

    // Now's window is the same as one ordinary day's, and as far from the episode as another's on the
    // other side: both count as at least as close as now, the farther two don't.
    @Test func anOrdinaryDayExactlyAsCloseAsNowCountsAsCloser() {
        let episode: [Double?] = [0, 0, 0]
        let now: [Double?] = [1, 1, 1]
        let days: [[Double?]] = [[1, 1, 1], [-1, -1, -1], [2, 2, 2], [-2, -2, -2]]
        let expected = 2

        let actual = EpisodeMatch(start: Date(timeIntervalSince1970: 0), values: episode, now: now, ordinaryDays: days)?.closerOrdinaryDays

        #expect(actual == expected)
    }

    // Now's window is the same as one ordinary day's, and every other day is farther: one day as close
    // in 20 is exactly the 5% share, which isn't under it, so no match; one in 21 is under it.
    @Test(arguments: [(20, false), (21, true)])
    func oneCloserDayMatchesOnlyUnderTheShare(ordinaryDays: Int, expected: Bool) {
        let episode: [Double?] = [0, 0, 0]
        let now: [Double?] = [1, 1, 1]
        let farther: [[Double?]] = (1..<ordinaryDays).map { $0.isMultiple(of: 2) ? [3, 3, 3] : [-3, -3, -3] }
        let days: [[Double?]] = [[1, 1, 1]] + farther

        let actual = EpisodeMatch(start: Date(timeIntervalSince1970: 0), values: episode, now: now, ordinaryDays: days)?.isMatch

        #expect(actual == expected)
    }

    // The first feature stands three deviations out both now and at the episode, which would drive a
    // match, but the other two are five deviations apart either way, so every ordinary day is closer:
    // no match, so no driver either.
    @Test func anEpisodeThatDoesNotMatchHasNoDrivers() throws {
        let episode: [Double?] = [3, 0, 0]
        let now: [Double?] = [3, 5, -5]
        let days = (0 ..< 20).map { (day: Int) -> [Double?] in
            let sign: Double = day.isMultiple(of: 2) ? 1 : -1
            return [sign, -sign, sign]
        }
        let expectedDrivers: [MatchDriver] = []

        let actual = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 0), values: episode, now: now, ordinaryDays: days))

        #expect(!actual.isMatch)
        #expect(actual.drivers == expectedDrivers)
    }

    // The eleven features of the day after the hour, which now's window takes from the forecast.
    @Test func theFeaturesAheadAreTheNextHoursAndTheLow() {
        let expected: Set<WindowFeature> = [
            .pressureChangeNext6Hours, .pressureChangeNext12Hours, .pressureChangeNext24Hours, .pressureLowNext24Hours, .pressureLowLevel,
            .temperatureChangeNext6Hours, .temperatureChangeNext12Hours, .temperatureChangeNext24Hours,
            .humidityChangeNext6Hours, .humidityChangeNext12Hours, .humidityChangeNext24Hours
        ]

        let actual = Set(WindowFeature.allCases.filter(\.isAhead))

        #expect(actual == expected)
    }
}
