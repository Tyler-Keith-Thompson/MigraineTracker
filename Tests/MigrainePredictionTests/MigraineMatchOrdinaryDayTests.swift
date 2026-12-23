import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

// Which days are ordinary for a person whose migraines come often: a day counts when its own hour is
// more than a day from every episode, its window free to reach one. The weather of each hour wanders
// on waves of different lengths, so every hour has a window to compare. Hours count from 1970 in
// GMT; day 100 begins at hour 2,400.
@Suite
struct MigraineMatchOrdinaryDayTests {
    // A migraine every 3 days for 90 days, at 8:00 and 14:00 by turns, as a person logs them at
    // different times: each gap leaves a day whose hour is more than a day from both episodes, so the
    // episodes are compared with now.
    @Test func aMigraineEveryThreeDaysForNinetyDaysIsComparedWithNow() throws {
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
        let firstDay = 100
        let episodes = (0 ..< 30).map { (index: Int) -> Int in (firstDay + 3 * index) * 24 + (index.isMultiple(of: 2) ? 8 : 14) }
        let now = (firstDay + 90) * 24 + 12
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(hour), label: false)
        }

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: episodes.map { Date(timeIntervalSince1970: Double($0) * 3_600) },
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(now), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(episodes[0]) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        guard case .compared(let comparison) = sut else {
            Issue.record("Expected a comparison, got \(sut)")
            return
        }
        #expect(!comparison.episodes.isEmpty)
        #expect(comparison.episodes.allSatisfy { $0.ordinaryDays >= MigraineMatch.fewestOrdinaryDays })
    }

    // A migraine every 3 days to the minute: every other day at that hour is exactly a day from one,
    // which isn't more than a day, so no day is ordinary, and after 90 days of logging the episodes
    // are too close together rather than waiting on more logging.
    @Test func aMigraineEveryThreeDaysAtTheSameMinuteIsTooCloseTogether() {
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
        let episodes = (0 ..< 30).map { (index: Int) -> Int in (100 + 3 * index) * 24 + 8 }
        let now = (190 * 24) + 12
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(hour), label: false)
        }

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: episodes.map { Date(timeIntervalSince1970: Double($0) * 3_600) },
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(now), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(episodes[0]) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        #expect(sut == .tooCloseTogether)
    }

    // A migraine every day for 30 days, at a different hour each day: every day's hour is within a
    // day of one, so more logging of the same can't bring an ordinary day.
    @Test func aMigraineEveryDayForThirtyDaysIsTooCloseTogether() {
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
        let episodes = (0 ..< 30).map { (day: Int) -> Int in (100 + day) * 24 + 7 + (day % 5) * 3 }
        let now = 130 * 24 + 2
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(hour), label: false)
        }

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: episodes.map { Date(timeIntervalSince1970: Double($0) * 3_600) },
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(now), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(episodes[0]) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        #expect(sut == .tooCloseTogether)
    }

    // The same daily migraines five days into logging: too soon to say they are too close together,
    // so the match still waits on more logging.
    @Test func someoneFiveDaysIntoLoggingStillCannotCompareYet() {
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
        let episodes = (0 ..< 5).map { (day: Int) -> Int in (100 + day) * 24 + 7 + (day % 5) * 3 }
        let now = 105 * 24 + 2
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(hour), label: false)
        }

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: episodes.map { Date(timeIntervalSince1970: Double($0) * 3_600) },
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(now), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(episodes[0]) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        #expect(sut == .cannotCompareYet)
    }

    // Daily migraines, logged from the first one's hour: at exactly 14 days of logging they are too
    // close together, an hour before it the match still waits.
    @Test(arguments: [(0, MigraineMatch.tooCloseTogether), (-1, .cannotCompareYet)])
    func episodesAreTooCloseTogetherFromFourteenDaysOfLogging(hoursFromFourteenDays: Int, expected: MigraineMatch) {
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
        let episodes = (0 ..< 14).map { (day: Int) -> Int in (100 + day) * 24 + 8 }
        let now = episodes[0] + 14 * 24 + hoursFromFourteenDays
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(hour), label: false)
        }

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: episodes.map { Date(timeIntervalSince1970: Double($0) * 3_600) },
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(now), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(episodes[0]) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        #expect(sut == expected)
    }

    // The first episode's days 2 and 4 after it come a day and a second from the second episode,
    // 3 days and a second after the first: the first is more than a day before it, the second less.
    // A second either way moves that day, and at exactly a day neither counts. The first's other
    // ordinary days: 2 to 9 days before it, and 5 to 9 after.
    @Test(arguments: [(-1.0, 14), (0, 13), (1, 14)])
    func aDayExactlyADayFromAnEpisodeIsNotOrdinaryAndOneASecondFurtherIs(secondsPastThreeDays: Double, expected: Int) throws {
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
        let firstStart = Date(timeIntervalSince1970: Double(first) * 3_600)
        let secondStart = firstStart.addingTimeInterval(3 * 86_400 + secondsPastThreeDays)
        let now = first + 10 * 24
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(hour), label: false)
        }

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: [firstStart, secondStart],
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(now), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(first - 10 * 24) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        guard case .compared(let comparison) = sut else {
            Issue.record("Expected a comparison, got \(sut)")
            return
        }
        let actual = try #require(comparison.episodes.first { $0.start == firstStart })
        #expect(actual.ordinaryDays == expected)
    }

    // Daily migraines for 21 days with a three-day break, logged from the first: the break's middle
    // day is two days from the episodes either side, the one ordinary day each of them has, and one is
    // fewer than the three a comparison needs, so they are too close together.
    @Test func oneOrdinaryDayAnEpisodeIsTooFewSoTheEpisodesAreTooCloseTogether() {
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
        let episodes = (Array(0 ... 9) + Array(13 ... 20)).map { (day: Int) -> Int in (100 + day) * 24 + 8 }
        let now = 120 * 24 + 10
        let examples = (0 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(hour), label: false)
        }

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: episodes.map { Date(timeIntervalSince1970: Double($0) * 3_600) },
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(now), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(episodes[0]) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        #expect(sut == .tooCloseTogether)
    }

    // An episode on day 2 of logging, then one every day from day 11 to day 200. Days 4 to 9 are
    // more than a day from every episode, ordinary days of the first episodes, which the later ones,
    // over 90 days on, can't reach. The history holds no weather before day 100, so nothing can be
    // compared; but as days of the early episodes could be read once the history holds them, the
    // match waits rather than calling the episodes too close together.
    @Test func whileAnyEpisodeHasOrdinaryDaysTheMatchWaitsRatherThanCallingThemTooCloseTogether() {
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
        let loggingStart = 100 * 24
        let episodes = ([2] + Array(11 ... 200)).map { (day: Int) -> Int in (100 + day) * 24 + 8 }
        let now = 300 * 24 + 10
        let examples = (200 * 24 ... now).map { (hour: Int) -> TrainingExample in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(hour), label: false)
        }

        let sut = MigraineMatch(
            examples: examples,
            episodeStarts: episodes.map { Date(timeIntervalSince1970: Double($0) * 3_600) },
            now: TrainingExample(hour: Date(timeIntervalSince1970: Double(now) * 3_600), features: features(now), label: false),
            loggingStart: Date(timeIntervalSince1970: Double(loggingStart) * 3_600),
            calendar: TrainingSet.gregorianInGMT
        )

        #expect(sut == .cannotCompareYet)
    }
}
