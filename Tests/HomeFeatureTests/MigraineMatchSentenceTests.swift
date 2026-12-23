import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PressureUnits
import PropertyBased
import Sampling
import Testing
@testable import HomeFeature
@testable import MigrainePrediction

// Each match is built from windows given by hand: an episode's, now's, and four ordinary days', each
// holding only the features named, so the drivers are the features where now and the episode both
// stand out from the ordinary days the same way.
@Suite
struct MigraineMatchSentenceTests {
    // The owner's case: two migraines, a front ahead. Against the ordinary days the low within a day
    // stands out most (about 9 deviations), then the temperature's drop (about 6), then the
    // pressure's fall over the next 12 hours (about 4.5).
    @Test func twoMigrainesAndAFrontAheadNameTheDaysAndWhatTheyShare() throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.pressureChangeNext12Hours: 1, .pressureLowNext24Hours: -1, .temperatureChangeNext6Hours: 1]),
            row([.pressureChangeNext12Hours: -1, .pressureLowNext24Hours: -3, .temperatureChangeNext6Hours: -1]),
            row([.pressureChangeNext12Hours: 2, .pressureLowNext24Hours: -2, .temperatureChangeNext6Hours: 0.5]),
            row([.pressureChangeNext12Hours: -2, .pressureLowNext24Hours: 0, .temperatureChangeNext6Hours: -0.5])
        ]
        let now = row([.pressureChangeNext12Hours: -7.2, .pressureLowNext24Hours: -12, .temperatureChangeNext6Hours: -5])
        let episode = row([.pressureChangeNext12Hours: -7, .pressureLowNext24Hours: -11.5, .temperatureChangeNext6Hours: -4.8])
        let first = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_000_000), values: episode, now: now, ordinaryDays: days))
        let second = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_300_000), values: episode, now: now, ordinaryDays: days))
        let match = MigraineMatch.compared(MatchComparison(episodes: [second, first]))
        let expectedText = "The forecast looks like the days of your 2 migraines: pressure falling 0.35 inHg to a low within a day, "
            + "temperature dropping over the next 6 hours, pressure falling 0.21 inHg over the next 12 hours."
        let expectedSpoken = "The forecast looks like the days of your 2 migraines: pressure falling 0.35 inches of mercury to a low "
            + "within a day, temperature dropping over the next 6 hours, pressure falling 0.21 inches of mercury over the next 12 hours."
        let expectedSummary = "The forecast looks like your migraine days."

        let actual = MigraineMatchSentence(match, of: .migraine, unit: .inchesOfMercury, locale: Locale(identifier: "en_US"))

        #expect(actual.text == expectedText)
        #expect(actual.accessibilityText == expectedSpoken)
        #expect(actual.summary == expectedSummary)
    }

    @Test func beforeAnyEpisodeCanBeComparedTheSummarySaysTheLoggingIsTooShort() {
        let expected = "Not enough logging yet to compare with your headache days."

        let actual = MigraineMatchSentence(.cannotCompareYet, of: .headache, unit: .hectopascals, locale: Locale(identifier: "en_US")).summary

        #expect(actual == expected)
    }

    @Test func thePressureIsWrittenInThePersonsUnit() throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.pressureChangeNext12Hours: 1, .pressureLowNext24Hours: -1, .temperatureChangeNext6Hours: 1]),
            row([.pressureChangeNext12Hours: -1, .pressureLowNext24Hours: -3, .temperatureChangeNext6Hours: -1]),
            row([.pressureChangeNext12Hours: 2, .pressureLowNext24Hours: -2, .temperatureChangeNext6Hours: 0.5]),
            row([.pressureChangeNext12Hours: -2, .pressureLowNext24Hours: 0, .temperatureChangeNext6Hours: -0.5])
        ]
        let now = row([.pressureChangeNext12Hours: -7.2, .pressureLowNext24Hours: -12, .temperatureChangeNext6Hours: -5])
        let episode = row([.pressureChangeNext12Hours: -7, .pressureLowNext24Hours: -11.5, .temperatureChangeNext6Hours: -4.8])
        let only = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_000_000), values: episode, now: now, ordinaryDays: days))
        let match = MigraineMatch.compared(MatchComparison(episodes: [only]))
        let expected = "The forecast looks like the day of your migraine: pressure falling 12.0 hPa to a low within a day, "
            + "temperature dropping over the next 6 hours, pressure falling 7.2 hPa over the next 12 hours."

        let actual = MigraineMatchSentence(match, of: .migraine, unit: .hectopascals, locale: Locale(identifier: "en_US")).text

        #expect(actual == expected)
    }

    // The first episode's window is now's; the second's is an ordinary day's, which three of the
    // four ordinary days are nearer to than now. The windows hold the last hours alone, as when the
    // forecast couldn't be read, so the sentence names the last day.
    @Test func oneOfTwoEpisodesMatchedSaysWhichShareOfThem() throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.pressureChangeLast3Hours: 1, .pressureChangeLast6Hours: 1, .pressureChangeLast12Hours: 1]),
            row([.pressureChangeLast3Hours: -1, .pressureChangeLast6Hours: -1, .pressureChangeLast12Hours: -1]),
            row([.pressureChangeLast3Hours: 2, .pressureChangeLast6Hours: 0, .pressureChangeLast12Hours: -2]),
            row([.pressureChangeLast3Hours: -2, .pressureChangeLast6Hours: 0, .pressureChangeLast12Hours: 2])
        ]
        let now = row([.pressureChangeLast3Hours: 0.1, .pressureChangeLast6Hours: 0.1, .pressureChangeLast12Hours: 0.1])
        let near = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_000_000), values: now, now: now, ordinaryDays: days))
        let far = try #require(EpisodeMatch(
            start: Date(timeIntervalSince1970: 1_797_300_000),
            values: row([.pressureChangeLast3Hours: 6, .pressureChangeLast6Hours: 6, .pressureChangeLast12Hours: 6]),
            now: now,
            ordinaryDays: days
        ))
        let match = MigraineMatch.compared(MatchComparison(episodes: [far, near]))
        let expected = "The last day looks like the day of 1 of your 2 headaches."

        let actual = MigraineMatchSentence(match, of: .headache, unit: .hectopascals, locale: Locale(identifier: "en_US")).text

        #expect(actual == expected)
    }

    @Test func twoOfThreeEpisodesMatchedSaysWhichShareOfThem() throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.pressureChangeLast3Hours: 1, .pressureChangeLast6Hours: 1, .pressureChangeLast12Hours: 1]),
            row([.pressureChangeLast3Hours: -1, .pressureChangeLast6Hours: -1, .pressureChangeLast12Hours: -1]),
            row([.pressureChangeLast3Hours: 2, .pressureChangeLast6Hours: 0, .pressureChangeLast12Hours: -2]),
            row([.pressureChangeLast3Hours: -2, .pressureChangeLast6Hours: 0, .pressureChangeLast12Hours: 2])
        ]
        let now = row([.pressureChangeLast3Hours: 0.1, .pressureChangeLast6Hours: 0.1, .pressureChangeLast12Hours: 0.1])
        let near = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_000_000), values: now, now: now, ordinaryDays: days))
        let far = try #require(EpisodeMatch(
            start: Date(timeIntervalSince1970: 1_797_300_000),
            values: row([.pressureChangeLast3Hours: 6, .pressureChangeLast6Hours: 6, .pressureChangeLast12Hours: 6]),
            now: now,
            ordinaryDays: days
        ))
        let match = MigraineMatch.compared(MatchComparison(episodes: [far, near, near]))
        let expected = "The last day looks like the days of 2 of your 3 episodes of joint pain."

        let actual = MigraineMatchSentence(match, of: .jointPain(nil), unit: .hectopascals, locale: Locale(identifier: "en_US")).text

        #expect(actual == expected)
    }

    // The last hours alone, as when the forecast couldn't be read.
    @Test func noEpisodeMatchedOverTheLastDaySaysNothingInItLooksLikeThem() throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.pressureChangeLast3Hours: 1, .pressureChangeLast6Hours: 1, .pressureChangeLast12Hours: 1]),
            row([.pressureChangeLast3Hours: -1, .pressureChangeLast6Hours: -1, .pressureChangeLast12Hours: -1]),
            row([.pressureChangeLast3Hours: 2, .pressureChangeLast6Hours: 0, .pressureChangeLast12Hours: -2]),
            row([.pressureChangeLast3Hours: -2, .pressureChangeLast6Hours: 0, .pressureChangeLast12Hours: 2])
        ]
        let far = try #require(EpisodeMatch(
            start: Date(timeIntervalSince1970: 1_797_300_000),
            values: row([.pressureChangeLast3Hours: 6, .pressureChangeLast6Hours: 6, .pressureChangeLast12Hours: 6]),
            now: row([.pressureChangeLast3Hours: 0.1, .pressureChangeLast6Hours: 0.1, .pressureChangeLast12Hours: 0.1]),
            ordinaryDays: days
        ))
        let match = MigraineMatch.compared(MatchComparison(episodes: [far]))
        let expected = "Nothing in the last day looks like your migraine days."

        let actual = MigraineMatchSentence(match, of: .migraine, unit: .inchesOfMercury, locale: Locale(identifier: "en_US"))

        #expect(actual.text == expected)
        #expect(actual.accessibilityText == expected)
        #expect(actual.summary == expected)
    }

    // The same windows with the next 6 hours' pressure change from the forecast: nothing matched,
    // and the sentence names the forecast.
    @Test func noEpisodeMatchedOverTheForecastSaysNothingInItLooksLikeThem() throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.pressureChangeLast3Hours: 1, .pressureChangeLast6Hours: 1, .pressureChangeNext6Hours: 1]),
            row([.pressureChangeLast3Hours: -1, .pressureChangeLast6Hours: -1, .pressureChangeNext6Hours: -1]),
            row([.pressureChangeLast3Hours: 2, .pressureChangeLast6Hours: 0, .pressureChangeNext6Hours: -2]),
            row([.pressureChangeLast3Hours: -2, .pressureChangeLast6Hours: 0, .pressureChangeNext6Hours: 2])
        ]
        let far = try #require(EpisodeMatch(
            start: Date(timeIntervalSince1970: 1_797_300_000),
            values: row([.pressureChangeLast3Hours: 6, .pressureChangeLast6Hours: 6, .pressureChangeNext6Hours: 6]),
            now: row([.pressureChangeLast3Hours: 0.1, .pressureChangeLast6Hours: 0.1, .pressureChangeNext6Hours: 0.1]),
            ordinaryDays: days
        ))
        let match = MigraineMatch.compared(MatchComparison(episodes: [far]))
        let expected = "Nothing in the forecast looks like your migraine days."

        let actual = MigraineMatchSentence(match, of: .migraine, unit: .inchesOfMercury, locale: Locale(identifier: "en_US"))

        #expect(actual.text == expected)
        #expect(actual.accessibilityText == expected)
        #expect(actual.summary == expected)
    }

    // A front in the last day alone, as when the forecast couldn't be read: the sentence says the last
    // day looks like the episode's, and names what it shares.
    @Test func aMatchOverTheLastDayAloneSaysTheLastDayLooksLikeIt() throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.pressureChangeLast12Hours: 1, .pressureChangeLast24Hours: 1, .temperatureChangeLast6Hours: 1]),
            row([.pressureChangeLast12Hours: -1, .pressureChangeLast24Hours: -1, .temperatureChangeLast6Hours: -1]),
            row([.pressureChangeLast12Hours: 2, .pressureChangeLast24Hours: 2, .temperatureChangeLast6Hours: 2]),
            row([.pressureChangeLast12Hours: -2, .pressureChangeLast24Hours: -2, .temperatureChangeLast6Hours: -2])
        ]
        let now = row([.pressureChangeLast12Hours: -7.2, .pressureChangeLast24Hours: -9, .temperatureChangeLast6Hours: -5])
        let episode = row([.pressureChangeLast12Hours: -7, .pressureChangeLast24Hours: -8.8, .temperatureChangeLast6Hours: -4.8])
        let only = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_000_000), values: episode, now: now, ordinaryDays: days))
        let match = MigraineMatch.compared(MatchComparison(episodes: [only]))
        let expected = "The last day looks like the day of your migraine: pressure falling 9.0 hPa over the last 24 hours, "
            + "pressure falling 7.2 hPa over the last 12 hours, temperature dropping over the last 6 hours."

        let actual = MigraineMatchSentence(match, of: .migraine, unit: .hectopascals, locale: Locale(identifier: "en_US")).text

        #expect(actual == expected)
    }

    @Test func beforeAnyEpisodeCanBeComparedItSaysItNeedsMoreDaysOfLogging() {
        let expected = "Headfront needs a few more days of logging to compare the forecast with your back pain days."

        let actual = MigraineMatchSentence(.cannotCompareYet, of: .backPain, unit: .inchesOfMercury, locale: Locale(identifier: "en_US"))

        #expect(actual.text == expected)
        #expect(actual.accessibilityText == expected)
    }

    // Episodes too close together for any ordinary day: the words say why, and promise nothing of
    // more logging, which wouldn't help.
    @Test func episodesTooCloseTogetherSayWhyAndPromiseNothingOfMoreLogging() {
        let expectedText = "Your migraines come too close together for Headfront to find enough days without one "
            + "to compare the forecast with."
        let expectedSummary = "Your migraines come too close together to compare with other days."

        let actual = MigraineMatchSentence(.tooCloseTogether, of: .migraine, unit: .inchesOfMercury, locale: Locale(identifier: "en_US"))

        #expect(actual.text == expectedText)
        #expect(actual.accessibilityText == expectedText)
        #expect(actual.summary == expectedSummary)
        #expect(!actual.text.contains("logging"))
        #expect(!actual.summary.contains("logging"))
    }

    @Test func episodesOfAnotherKindTooCloseTogetherAreNamedByTheirKind() {
        let expected = "Your episodes of joint pain come too close together for Headfront to find enough days without one "
            + "to compare the forecast with."

        let actual = MigraineMatchSentence(.tooCloseTogether, of: .jointPain(nil), unit: .hectopascals, locale: Locale(identifier: "en_US")).text

        #expect(actual == expected)
    }

    // Now's window is the episode's, every feature at the ordinary days' mean: the closest a window
    // can come, though nothing stands out to name.
    @Test func aMatchWithNoFeatureStandingOutNamesTheDaysAlone() throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.pressureChangeLast3Hours: 1, .pressureChangeLast6Hours: 1, .pressureChangeLast12Hours: 1]),
            row([.pressureChangeLast3Hours: -1, .pressureChangeLast6Hours: -1, .pressureChangeLast12Hours: -1]),
            row([.pressureChangeLast3Hours: 2, .pressureChangeLast6Hours: 0, .pressureChangeLast12Hours: -2]),
            row([.pressureChangeLast3Hours: -2, .pressureChangeLast6Hours: 0, .pressureChangeLast12Hours: 2])
        ]
        let now = row([.pressureChangeLast3Hours: 0, .pressureChangeLast6Hours: 0, .pressureChangeLast12Hours: 0])
        let first = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_000_000), values: now, now: now, ordinaryDays: days))
        let second = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_300_000), values: now, now: now, ordinaryDays: days))
        let match = MigraineMatch.compared(MatchComparison(episodes: [second, first]))
        let expected = "The last day looks like the days of your 2 migraines."

        let actual = MigraineMatchSentence(match, of: .migraine, unit: .inchesOfMercury, locale: Locale(identifier: "en_US")).text

        #expect(actual == expected)
    }

    // The pressure and the humidity rising, and a high low ahead, each standing out from the ordinary
    // days (the humidity by about 6 deviations, the low by 4.4, the pressure's rise by 3.8, the order
    // they are said in): each rise is said as a rise, the low's level and the pressure's rise written
    // in the person's unit, and the humidity in words alone.
    @Test func risesAndTheLowsLevelAreSaidAsTheyAre() throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.pressureChangeLast24Hours: 1, .pressureLowLevel: 1_014, .humidityChangeLast6Hours: 1]),
            row([.pressureChangeLast24Hours: -1, .pressureLowLevel: 1_012, .humidityChangeLast6Hours: -1]),
            row([.pressureChangeLast24Hours: 2, .pressureLowLevel: 1_015, .humidityChangeLast6Hours: 2]),
            row([.pressureChangeLast24Hours: -2, .pressureLowLevel: 1_011, .humidityChangeLast6Hours: -2])
        ]
        let now = row([.pressureChangeLast24Hours: 6, .pressureLowLevel: 1_020, .humidityChangeLast6Hours: 9])
        let only = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_000_000), values: now, now: now, ordinaryDays: days))
        let match = MigraineMatch.compared(MatchComparison(episodes: [only]))
        let expected = "The forecast looks like the day of your migraine: humidity rising over the last 6 hours, "
            + "a low of 1020 hPa within a day, pressure rising 6.0 hPa over the last 24 hours."

        let actual = MigraineMatchSentence(match, of: .migraine, unit: .hectopascals, locale: Locale(identifier: "en_US")).text

        #expect(actual == expected)
    }

    @Test func fallsOfTheHumidityAndTheTemperatureAreSaidInWords() throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.humidityChangeNext24Hours: 1, .temperatureChangeLast3Hours: 1, .temperatureChangeNext24Hours: 1]),
            row([.humidityChangeNext24Hours: -1, .temperatureChangeLast3Hours: -1, .temperatureChangeNext24Hours: -1]),
            row([.humidityChangeNext24Hours: 2, .temperatureChangeLast3Hours: 2, .temperatureChangeNext24Hours: 2]),
            row([.humidityChangeNext24Hours: -2, .temperatureChangeLast3Hours: -2, .temperatureChangeNext24Hours: -2])
        ]
        let now = row([.humidityChangeNext24Hours: -9, .temperatureChangeLast3Hours: -6, .temperatureChangeNext24Hours: -3])
        let only = try #require(EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_000_000), values: now, now: now, ordinaryDays: days))
        let match = MigraineMatch.compared(MatchComparison(episodes: [only]))
        let expected = "The forecast looks like the day of your migraine: humidity falling over the next 24 hours, "
            + "temperature dropping over the last 3 hours, temperature dropping over the next 24 hours."

        let actual = MigraineMatchSentence(match, of: .migraine, unit: .hectopascals, locale: Locale(identifier: "en_US")).text

        #expect(actual == expected)
    }

    // Against a naive reference: whatever share of the falls stand out, and by however much, the
    // sentence is the days, then each driver's words in the comparison's order, in the reference's
    // own phrasing, and never names a cause or an aura. propertyCheck supplies only the seed; every
    // value is drawn from a SwiftPRNG generator, so a failure replays from the seed in its message.
    @Test("Every driver is said once, in order, and nothing names a cause", .tags(.randomized))
    func everyDriverIsSaidOnceInOrderAndNothingNamesACause() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
            let features: [WindowFeature] = [.pressureChangeLast3Hours, .temperatureChangeNext6Hours, .humidityChangeNext12Hours]
            let days = [1.0, -1, 2, -2].map { value in row(Dictionary(uniqueKeysWithValues: features.map { ($0, value) })) }
            let sizes = features.map { _ in generator.bernoulli(0.5) ? Double(generator.integer(in: 4 ... 60)) / 2 : 0 }
            let now = row(Dictionary(uniqueKeysWithValues: zip(features, sizes.map { -$0 })))
            guard let only = EpisodeMatch(start: Date(timeIntervalSince1970: 1_797_000_000), values: now, now: now, ordinaryDays: days) else {
                Issue.record("The episode couldn't be compared")
                return
            }
            let comparison = MatchComparison(episodes: [only])
            func reference(_ feature: WindowFeature) -> String {
                let size = sizes[features.firstIndex(of: feature) ?? 0]
                switch feature {
                case .pressureChangeLast3Hours: return "pressure falling \(String(format: "%.1f", size)) hPa over the last 3 hours"
                case .temperatureChangeNext6Hours: return "temperature dropping over the next 6 hours"
                default: return "humidity falling over the next 12 hours"
                }
            }
            let head = "The forecast looks like the day of your migraine"
            let expected = comparison.drivers.isEmpty ? head + "." : head + ": " + comparison.drivers.map(reference).joined(separator: ", ") + "."

            let actual = MigraineMatchSentence(.compared(comparison), of: .migraine, unit: .hectopascals, locale: Locale(identifier: "en_US")).text

            #expect(actual == expected)
            #expect(comparison.drivers.count == sizes.filter { $0 > 0 }.count)
            #expect(!actual.localizedCaseInsensitiveContains("cause"))
            #expect(!actual.localizedCaseInsensitiveContains("aura"))
        }
    }
}
