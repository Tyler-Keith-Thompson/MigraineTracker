import Foundation
import InsightsModule
import MigraineLog
import PressureUnits
import SummaryWriting
import Testing
import TrainingSetModule
@testable import InsightsFeature

// The words of the weather around the latest episodes: the summary the template writes from its
// facts, each line of an episode's card, and how often ordinary days at the same hour did as much.
// In GMT and US English. Each test is self-contained.
@Suite("InsightsFeature: the words of the weather around the latest episodes")
struct InsightsWeatherCopyTests {
    // The owner's week: both migraines had the pressure fall and keep falling 15 hours to the lowest
    // of the week, the temperature drop 10 °C over 6 hours and the humidity rise 25 points, all three
    // together; on Dec 18 the temperature and humidity did the same but the pressure stopped at
    // 1,014 hPa.
    @Test func theSummaryOfAWeekLikeTheOwnersSaysWhatTheyShared() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let rate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 1)
        let summary = WeatherSummary(
            episodes: 2,
            changes: [
                SharedChange(event: .pressureFellOverTwelveHours, episodes: 2, typicalSize: -3.5, rate: rate),
                SharedChange(event: .pressureLow, episodes: 2, typicalSize: 1_004.05, rate: rate),
                SharedChange(event: .temperatureDroppedOverThreeHours, episodes: 2, typicalSize: -6, rate: rate),
                SharedChange(event: .temperatureDroppedOverSixHours, episodes: 2, typicalSize: -10, rate: rate),
                SharedChange(event: .humidityRoseOverSixHours, episodes: 2, typicalSize: 25, rate: rate),
                SharedChange(event: .pressureFellAsAirCooledAndDampened, episodes: 2, typicalSize: nil, rate: rate)
            ],
            low: SharedLow(episodes: 2, typicalHours: 15, typicalLevel: 1_004.05, lowestOfWeek: 2, belowTenthPercentile: 2),
            nearMiss: NearMiss(
                hour: Date(timeIntervalSince1970: 1_797_577_200),
                matched: [.temperatureDroppedOverThreeHours, .temperatureDroppedOverSixHours, .humidityRoseOverSixHours],
                missed: [.pressureFellOverTwelveHours, .pressureLow, .pressureFellAsAirCooledAndDampened],
                matchedLow: false,
                low: LowAhead(
                    startLevel: 1_014,
                    lowLevel: 1_014,
                    hoursToLow: 0,
                    hoursKnown: 24,
                    roseAfter: true,
                    isLowestOfWeek: false,
                    isBelowTenthPercentile: false
                ),
                fellBefore: true
            ),
            checked: 13
        )
        let expected = "Around both your migraines, the pressure was falling and kept falling for about 15 hours, to the lowest of the week "
            + "(about 29.65 inHg). The temperature also dropped about 18 °F over 6 hours, and the humidity rose about 25 points over 6 "
            + "hours. All three came within the same 6 hours. On Dec 18 the temperature and the humidity did the same, but the pressure "
            + "stopped falling near 29.94 inHg, and no migraine came."

        let actual = InsightsCopy.summary(summary, kind: .migraine, units: units)

        #expect(actual == expected)
    }

    // Three migraines: the pressure fell around all 3, the temperature around 2, said each with its
    // own count; no low, no near miss.
    @Test func changesAroundFewerEpisodesGetTheirOwnCount() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let rate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 2)
        let summary = WeatherSummary(
            episodes: 3,
            changes: [
                SharedChange(event: .pressureFellOverTwelveHours, episodes: 3, typicalSize: -4, rate: rate),
                SharedChange(event: .temperatureDroppedOverThreeHours, episodes: 2, typicalSize: -5, rate: rate)
            ],
            low: nil,
            nearMiss: nil,
            checked: 20
        )
        let expected = "Around all 3 of your latest migraines, the pressure fell about 0.12 inHg over 12 hours. "
            + "Around 2 of them, the temperature dropped about 9 °F over 3 hours."

        let actual = InsightsCopy.summary(summary, kind: .migraine, units: units)

        #expect(actual == expected)
    }

    // One headache, in metric units: the humidity alone, then the low reached without the fall
    // shared, at the person's lows but not the week's lowest; 2 of 3 with the pressure down at the
    // person's lows and nothing else.
    @Test func theSummaryOpensOnTheEpisodesAndNamesTheLowItReached() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let rate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 2)
        let summaries = [
            WeatherSummary(
                episodes: 1,
                changes: [SharedChange(event: .humidityRoseOverThreeHours, episodes: 1, typicalSize: 12.4, rate: rate)],
                low: nil, nearMiss: nil, checked: 20
            ),
            WeatherSummary(
                episodes: 1,
                changes: [SharedChange(event: .pressureLow, episodes: 1, typicalSize: 1_000.2, rate: rate)],
                low: SharedLow(episodes: 1, typicalHours: 1, typicalLevel: 1_000.2, lowestOfWeek: 0, belowTenthPercentile: 1),
                nearMiss: nil, checked: 20
            ),
            WeatherSummary(
                episodes: 3,
                changes: [SharedChange(event: .pressureLow, episodes: 2, typicalSize: 999.6, rate: rate)],
                low: nil, nearMiss: nil, checked: 20
            )
        ]
        let expected = [
            "Around your headache, the humidity rose about 12 points over 3 hours.",
            "Around your headache, the pressure kept falling for about 1 hour, to one of your lowest readings (about 1000 hPa).",
            "Around 2 of your 3 latest headaches, the pressure was down at one of your lowest readings (about 1000 hPa)."
        ]

        let actual = summaries.map { InsightsCopy.summary($0, kind: .headache, units: units) }

        #expect(actual == expected)
    }

    // Nothing shared: no summary, and no draft for a writer.
    @Test func aSummaryOfNothingSharedHasNoWords() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let summary = WeatherSummary(episodes: 2, changes: [], low: nil, nearMiss: nil, checked: 26)

        let actual = InsightsCopy.summary(summary, kind: .migraine, units: units)

        #expect(actual == nil)
        #expect(InsightsCopy.summaryDraft(summary, kind: .migraine, units: units) == nil)
    }

    // The draft a writer gets: each sentence a fact, and the template the same sentences together.
    @Test func theDraftHoldsEachSentenceAsAFactAndTheTemplate() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let rate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 2)
        let summary = WeatherSummary(
            episodes: 3,
            changes: [
                SharedChange(event: .pressureFellOverTwelveHours, episodes: 3, typicalSize: -4, rate: rate),
                SharedChange(event: .temperatureDroppedOverThreeHours, episodes: 2, typicalSize: -5, rate: rate)
            ],
            low: nil,
            nearMiss: nil,
            checked: 20
        )
        let expected = SummaryDraft(
            facts: [
                "Around all 3 of your latest migraines, the pressure fell about 0.12 inHg over 12 hours.",
                "Around 2 of them, the temperature dropped about 9 °F over 3 hours."
            ],
            template: "Around all 3 of your latest migraines, the pressure fell about 0.12 inHg over 12 hours. "
                + "Around 2 of them, the temperature dropped about 9 °F over 3 hours."
        )

        let actual = InsightsCopy.summaryDraft(summary, kind: .migraine, units: units)

        #expect(actual == expected)
    }

    // A near miss names what it did instead: the pressure held near a level it hadn't fallen to; the
    // temperature didn't drop as far; one with no part matched whole says nothing.
    @Test func aNearMissSaysWhatTheDayDidInstead() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let rate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 1)
        let changes = [
            SharedChange(event: .pressureFellOverTwelveHours, episodes: 1, typicalSize: -4, rate: rate),
            SharedChange(event: .temperatureDroppedOverThreeHours, episodes: 1, typicalSize: -5, rate: rate)
        ]
        let steady = LowAhead(
            startLevel: 1_016,
            lowLevel: 1_016,
            hoursToLow: 0,
            hoursKnown: 24,
            roseAfter: true,
            isLowestOfWeek: false,
            isBelowTenthPercentile: false
        )
        let hour = Date(timeIntervalSince1970: 1_797_577_200)
        let misses = [
            NearMiss(
                hour: hour,
                matched: [.temperatureDroppedOverThreeHours],
                missed: [.pressureFellOverTwelveHours],
                matchedLow: nil,
                low: steady,
                fellBefore: false
            ),
            NearMiss(
                hour: hour,
                matched: [.pressureFellOverTwelveHours],
                missed: [.temperatureDroppedOverThreeHours],
                matchedLow: nil,
                low: steady,
                fellBefore: true
            )
        ]
        let expected = [
            "Around your migraine, the pressure fell about 4 hPa over 12 hours. The temperature also dropped about 5 °C over 3 hours. "
                + "On Dec 18 the temperature did the same, but the pressure held near 1016 hPa, and no migraine came.",
            "Around your migraine, the pressure fell about 4 hPa over 12 hours. The temperature also dropped about 5 °C over 3 hours. "
                + "On Dec 18 the pressure did the same, but the temperature didn't drop as far, and no migraine came."
        ]

        let actual = misses.map { miss in
            InsightsCopy.summary(WeatherSummary(episodes: 1, changes: changes, low: nil, nearMiss: miss, checked: 20), kind: .migraine, units: units)
        }

        #expect(actual == expected)
    }

    // A card's lines: when it was logged and why the hours after count, the pressure then, the
    // heading before, a change over its span with its rate, one with no rate, and the rest in one
    // sentence (nothing at all when there is no rest).
    @Test func anEpisodeCardSaysWhenItWasLoggedAndEachChange() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        // 19 December 2026, 22:10 UTC; 14 December, 19:20. The locale's time keeps "PM" with its
        // digits by a narrow no-break space.
        let night = Date(timeIntervalSince1970: 1_797_718_200)
        let evening = Date(timeIntervalSince1970: 1_797_276_000)
        let expected = [
            "Your migraine on Dec 19",
            "Logged at 10:10\u{202F}PM. Pain can start hours after a migraine is logged, so Headfront looks at the hours before and after.",
            "Logged at 7:20\u{202F}PM. Pain can start hours after an episode of back pain is logged, "
                + "so Headfront looks at the hours before and after.",
            "The pressure was 29.93 inHg then.",
            "Before",
            "The temperature fell 18 °F in the 6 hours before. Evenings here often do: about 3 days in 5.",
            "The humidity rose 25 points in the 6 hours before.",
            "The pressure fell 0.06 inHg in the 3 hours before. Nights here seldom do: about 1 day in 8.",
            "The pressure and the humidity held steady.",
            "The temperature changed as on ordinary nights.",
            "The pressure held steady, and the temperature and the humidity changed as on ordinary evenings."
        ]

        let actual = [
            InsightsCopy.episodeHeading(night, kind: .migraine, units: units),
            InsightsCopy.logged(night, kind: .migraine, units: units),
            InsightsCopy.logged(evening, kind: .backPain, units: units),
            InsightsCopy.pressureThen(1_013.5, units: units),
            InsightsCopy.beforeHeading,
            InsightsCopy.change(
                ChangeBefore(quantity: .temperature, hours: 6, change: -10, rate: BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 24)),
                start: evening, units: units
            ),
            InsightsCopy.change(ChangeBefore(quantity: .humidity, hours: 6, change: 25, rate: nil), start: night, units: units),
            InsightsCopy.change(
                ChangeBefore(quantity: .pressure, hours: 3, change: -2, rate: BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 5)),
                start: night, units: units
            ),
            InsightsCopy.unremarkable(ordinary: [], steady: [.pressure, .humidity], start: night, units: units),
            InsightsCopy.unremarkable(ordinary: [.temperature], steady: [], start: night, units: units),
            InsightsCopy.unremarkable(ordinary: [.temperature, .humidity], steady: [.pressure], start: evening, units: units)
        ]
        let actualNone = InsightsCopy.unremarkable(ordinary: [], steady: [], start: night, units: units)

        #expect(actual == expected)
        #expect(actualNone == nil)
    }

    // The rate in words at each of its edges, at 22:00 (night).
    @Test(arguments: [
        (0, "None of your 40 ordinary nights did."),
        (1, "Nights here rarely do."),
        (2, "Nights here seldom do: about 1 day in 50."),
        (24, "Nights here seldom do: about 1 day in 4."),
        (25, "Nights here sometimes do: about 1 day in 4."),
        (50, "Nights here often do: about 1 day in 2."),
        (55, "Nights here often do: about 3 days in 5."),
        (89, "Nights here often do: about 4 days in 5."),
        (90, "Nights here nearly always do.")
    ])
    func theRateIsSaidInDaysByItsSize(exposed: Int, expected: String) {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let days = exposed == 0 ? 40 : 100

        let actual = InsightsCopy.rate(
            BaseRate(ordinaryDays: days, exposedOrdinaryDays: exposed),
            at: Date(timeIntervalSince1970: 1_797_717_600),
            units: units
        )

        #expect(actual == expected)
    }

    // The part of the day by the logged hour: mornings from 5:00, afternoons from noon, evenings from
    // 17:00, nights from 21:00 to 4:59.
    @Test(arguments: [
        (4, "Nights"),
        (5, "Mornings"),
        (11, "Mornings"),
        (12, "Afternoons"),
        (16, "Afternoons"),
        (17, "Evenings"),
        (20, "Evenings"),
        (21, "Nights")
    ])
    func theRateNamesThePartOfTheDay(hour: Int, expected: String) {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        // 19 December 2026, 00:00 UTC, then the hour.
        let start = Date(timeIntervalSince1970: 1_797_638_400 + Double(hour) * 3_600)

        let actual = InsightsCopy.rate(BaseRate(ordinaryDays: 10, exposedOrdinaryDays: 1), at: start, units: units)

        #expect(actual?.hasPrefix(expected) == true)
    }

    // What came in the hours after, and where the pressure went in the day after.
    @Test func theHoursAfterSayWhatCameAndWhereThePressureWent() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let night = Date(timeIntervalSince1970: 1_797_718_200)
        let expected = [
            "After",
            "After (5 of 8 hours so far)",
            "Headfront doesn't have these hours yet.",
            "Nothing Headfront checks changed much.",
            "The temperature dropped 7 °F over 3 hours. Nights here seldom do: about 1 day in 20.",
            "The pressure fell 0.1 inHg over 12 hours.",
            "The humidity rose 16 points over 6 hours.",
            "The pressure fell as the temperature dropped and the humidity rose, all within 6 hours.",
            "Afterwards the pressure kept falling for 15 hours, to 29.64 inHg, the lowest of that week.",
            "Afterwards the pressure kept falling for 1 hour, to 29.64 inHg, one of your lowest readings.",
            "Afterwards the pressure kept falling for 15 hours, to 29.64 inHg.",
            "So far the pressure has kept falling for 5 hours, to 29.80 inHg.",
            "So far the pressure has kept falling for 24 hours, to 29.64 inHg.",
            "Afterwards the pressure didn't fall any further.",
            "So far the pressure hasn't fallen any further.",
            "Headfront doesn't have the hours after it yet."
        ]

        let actual = [
            InsightsCopy.afterHeading(known: 8),
            InsightsCopy.afterHeading(known: 5),
            InsightsCopy.nothingAfter(known: 0),
            InsightsCopy.nothingAfter(known: 3),
            InsightsCopy.eventAfter(
                EventOccurrence(event: .temperatureDroppedOverThreeHours, size: -4, rate: BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 2)),
                start: night, units: units
            ),
            InsightsCopy.eventAfter(EventOccurrence(event: .pressureFellOverTwelveHours, size: -3.5, rate: nil), start: night, units: units),
            InsightsCopy.eventAfter(EventOccurrence(event: .humidityRoseOverSixHours, size: 16, rate: nil), start: night, units: units),
            InsightsCopy.eventAfter(EventOccurrence(event: .pressureFellAsAirCooledAndDampened, size: nil, rate: nil), start: night, units: units),
            InsightsCopy.lowAhead(
                LowAhead(
                    startLevel: 1_013.5,
                    lowLevel: 1_003.7,
                    hoursToLow: 15,
                    hoursKnown: 24,
                    roseAfter: true,
                    isLowestOfWeek: true,
                    isBelowTenthPercentile: true
                ),
                units: units
            ),
            InsightsCopy.lowAhead(
                LowAhead(
                    startLevel: 1_013.5,
                    lowLevel: 1_003.7,
                    hoursToLow: 1,
                    hoursKnown: 24,
                    roseAfter: true,
                    isLowestOfWeek: false,
                    isBelowTenthPercentile: true
                ),
                units: units
            ),
            InsightsCopy.lowAhead(
                LowAhead(
                    startLevel: 1_013.5,
                    lowLevel: 1_003.7,
                    hoursToLow: 15,
                    hoursKnown: 24,
                    roseAfter: true,
                    isLowestOfWeek: false,
                    isBelowTenthPercentile: false
                ),
                units: units
            ),
            InsightsCopy.lowAhead(
                LowAhead(
                    startLevel: 1_013.5,
                    lowLevel: 1_009.2,
                    hoursToLow: 5,
                    hoursKnown: 5,
                    roseAfter: false,
                    isLowestOfWeek: true,
                    isBelowTenthPercentile: false
                ),
                units: units
            ),
            InsightsCopy.lowAhead(
                LowAhead(
                    startLevel: 1_013.5,
                    lowLevel: 1_003.7,
                    hoursToLow: 24,
                    hoursKnown: 24,
                    roseAfter: false,
                    isLowestOfWeek: true,
                    isBelowTenthPercentile: true
                ),
                units: units
            ),
            InsightsCopy.lowAhead(
                LowAhead(
                    startLevel: 1_013.5,
                    lowLevel: 1_013.2,
                    hoursToLow: 3,
                    hoursKnown: 24,
                    roseAfter: true,
                    isLowestOfWeek: false,
                    isBelowTenthPercentile: false
                ),
                units: units
            ),
            InsightsCopy.lowAhead(
                LowAhead(
                    startLevel: 1_013.5,
                    lowLevel: 1_013.5,
                    hoursToLow: 0,
                    hoursKnown: 6,
                    roseAfter: false,
                    isLowestOfWeek: false,
                    isBelowTenthPercentile: false
                ),
                units: units
            ),
            InsightsCopy.lowAhead(nil, units: units)
        ]

        #expect(actual == expected)
    }

    // None of the new words claims a cause or names an aura: not everyone has auras, and the screen
    // shows what came before, not why.
    @Test func theWeatherWordsClaimNoCauseAndNameNoAura() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let night = Date(timeIntervalSince1970: 1_797_718_200)
        let rate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 2)
        let forbidden = ["cause", "trigger", "because", "aura"]
        let summary = WeatherSummary(
            episodes: 2,
            changes: HourMatchedEvent.allCases.map { SharedChange(event: $0, episodes: 2, typicalSize: -4, rate: rate) },
            low: SharedLow(episodes: 2, typicalHours: 15, typicalLevel: 1_004, lowestOfWeek: 2, belowTenthPercentile: 2),
            nearMiss: nil,
            checked: 26
        )
        let words = [
            InsightsCopy.summary(summary, kind: .migraine, units: units) ?? "",
            InsightsCopy.nothingUnusual(checked: 26, episodes: 2, kind: .migraine),
            InsightsCopy.logged(night, kind: .migraine, units: units),
            InsightsCopy.lowAhead(nil, units: units)
        ] + HourMatchedEvent.allCases.map { event in
            InsightsCopy.eventAfter(EventOccurrence(event: event, size: -4, rate: rate), start: night, units: units)
        }

        for phrase in words.map({ $0.lowercased() }) {
            #expect(!forbidden.contains { phrase.contains($0) }, "\(phrase)")
        }
    }

    // One migraine at 22:20 on Dec 19 after 20 still days: over the 6 hours to it the pressure fell
    // 2 hPa, the temperature dropped 3.5 °C and the humidity rose 12 points, short of each one's own
    // event, so all three together is all the summary shares. It says so in a clause of its own
    // rather than nothing, so the screen never says nothing was unusual while something was.
    @Test func theThreeTogetherAloneStillMakeASummary() throws {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let hour = 499_366
        let start = Date(timeIntervalSince1970: Double(hour) * 3_600 + 1_200)
        let examples = ((hour - 20 * 24) ... (hour + 8)).map { candidate in
            let episode = candidate == hour
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(candidate) * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_016, rateOfChange: nil, threeHourChange: 0, sixHourChange: episode ? -2 : 0,
                        twelveHourChange: episode ? -2 : 0, twentyFourHourChange: 0
                    ),
                    barometer: nil,
                    conditions: TrainingExample.WeatherConditionsFeatures(
                        temperature: TrainingExample.ConditionFeatures(
                            threeHourChange: 0, sixHourChange: episode ? -3.5 : 0, twelveHourChange: 0, twentyFourHourChange: 0
                        ),
                        relativeHumidity: TrainingExample.ConditionFeatures(
                            threeHourChange: 0, sixHourChange: episode ? 12 : 0, twelveHourChange: 0, twentyFourHourChange: 0
                        )
                    )
                ),
                label: false
            )
        }
        let around = try #require(try Insights(
            examples: examples,
            episodes: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: Double(hour + 8) * 3_600)
        ).weatherAround)
        let expected = "Around your migraine, the pressure fell as the temperature dropped and the humidity rose, all within 6 hours."

        let actual = InsightsCopy.summary(around.summary, kind: .migraine, units: units)

        #expect(around.summary.changes.map(\.event) == [.pressureFellAsAirCooledAndDampened])
        #expect(actual == expected)
    }

    // An early sign shows beside the summary unless the summary's words say its change: the three
    // together say the pressure fell, the temperature fell and the humidity rose; the temperature's
    // drop says it fell, not the humidity; a low the pressure kept falling to says it fell, from the
    // barometer too; the pressure down at the person's lows says no fall; nothing says a wet day.
    @Test(arguments: [
        ([HourMatchedEvent.pressureFellAsAirCooledAndDampened], false, [Exposure.wetDay]),
        (
            [.temperatureDroppedOverSixHours], false,
            [.weatherPressureFellOverDay, .weatherPressureFellFast, .barometerPressureFellFast, .humidityRoseOverDay, .wetDay]
        ),
        ([], true, [.temperatureFellOverDay, .humidityRoseOverDay, .wetDay]),
        (
            [.pressureLow], false,
            [
                .weatherPressureFellOverDay, .weatherPressureFellFast, .barometerPressureFellFast,
                .temperatureFellOverDay, .humidityRoseOverDay, .wetDay
            ]
        )
    ])
    func earlySignsTheSummarySaysAreLeftOut(shared: [HourMatchedEvent], low: Bool, expected: [Exposure]) {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let rate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 1)
        let summary = WeatherSummary(
            episodes: 2,
            changes: shared.map { event in
                SharedChange(event: event, episodes: 2, typicalSize: event == .pressureLow ? 1_000 : event.threshold.map { -$0 }, rate: rate)
            },
            low: low ? SharedLow(episodes: 2, typicalHours: 15, typicalLevel: 1_004, lowestOfWeek: 2, belowTenthPercentile: 2) : nil,
            nearMiss: nil,
            checked: 20
        )
        let exposures: [Exposure] = [
            .weatherPressureFellOverDay, .weatherPressureFellFast, .barometerPressureFellFast, .temperatureFellOverDay, .humidityRoseOverDay, .wetDay
        ]
        let signs = exposures.map { EarlySign(exposure: $0, episodeStarts: [], baseRate: rate) }

        let actual = InsightsCopy.signsNotInSummary(signs, summary: summary, units: units).map(\.exposure)

        #expect(actual == expected)
    }
}
