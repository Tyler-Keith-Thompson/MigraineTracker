import Foundation
import InsightsModule
import MigraineLog
import PressureUnits
import SummaryWriting
import Testing
import TrainingSetModule
@testable import InsightsFeature

// The words of the weather around the latest episodes: the summary the template writes from its
// facts, and each line of an episode's card. In GMT and US English, episodes at 22:10 on Dec 19
// unless a test says. Each test is self-contained.
@Suite("InsightsFeature: the words of the weather around the latest episodes")
struct InsightsWeatherCopyTests {
    // Both migraines: the pressure fell and kept falling 15 hours to the lowest of the week, rare at
    // night; the temperature dropped 11 °C and the humidity rose 30 points, all three within the same
    // 6 hours, both common at night; on Dec 17 the temperature and humidity did the same but the
    // pressure stopped at 1,014 hPa.
    @Test func theSummaryNamesWhatTheEpisodesSharedWithHowOrdinaryItIs() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let starts = [Date(timeIntervalSince1970: 1_797_718_200), Date(timeIntervalSince1970: 1_797_286_800)]
        let summary = WeatherSummary(
            starts: starts,
            changes: [
                SharedChange(change: .pressureFell, episodes: 2, typicalSize: -5.8, rate: BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 0)),
                SharedChange(change: .temperatureFell, episodes: 2, typicalSize: -11, rate: BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 40)),
                SharedChange(change: .humidityRose, episodes: 2, typicalSize: 30, rate: BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 38))
            ],
            together: 2,
            low: SharedLow(episodes: 2, typicalHours: 15, typicalLevel: 1_004.05, lowestOfWeek: 2, belowTenthPercentile: 2),
            nearMiss: NearMiss(
                hour: Date(timeIntervalSince1970: 1_797_544_800),
                matched: [.temperatureFell, .humidityRose],
                missed: [.pressureFell],
                matchedLow: false,
                low: LowAhead(
                    startLevel: 1_014.17, lowLevel: 1_014.17, hoursToLow: 0, hoursKnown: 24, roseAfter: true, isLowestOfWeek: false,
                        isBelowTenthPercentile: false
                ),
                fellBefore: true
            ),
            checked: 21
        )
        let around = WeatherAround(
            episodes: starts.map { EpisodeWeather(start: $0, pressure: 1_013.5, around: [], low: nil) },
            summary: summary
        )
        let expected = "Around both your migraines, the pressure was falling and kept falling for about 15 hours, to the lowest of the week "
            + "(about 29.65 inHg); that's unusual for your nights. The temperature dropped about 20 °F and the humidity rose about 30 "
            + "points, all within the same 6 hours; nights often cool and turn damp like this too. On Dec 17 the temperature and the "
            + "humidity did the same, but the pressure stopped falling near 29.95 inHg, and no migraine came."

        let actual = InsightsCopy.summary(around, kind: .migraine, units: units)

        #expect(actual == expected)
    }

    // Three migraines: the pressure fell around all 3, the temperature around 2, said with its own
    // count; no rate, so no qualifier; no low, no near miss.
    @Test func aChangeAroundFewerEpisodesSaysHowMany() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let starts = [1_797_718_200, 1_797_458_400, 1_797_199_200].map { Date(timeIntervalSince1970: $0) }
        let around = WeatherAround(
            episodes: starts.map { EpisodeWeather(start: $0, pressure: 1_013, around: [], low: nil) },
            summary: WeatherSummary(
                starts: starts,
                changes: [
                    SharedChange(change: .pressureFell, episodes: 3, typicalSize: -4, rate: nil),
                    SharedChange(change: .temperatureFell, episodes: 2, typicalSize: -5, rate: nil)
                ],
                together: nil,
                low: nil,
                nearMiss: nil,
                checked: 20
            )
        )
        let expected = "Around all 3 of your latest migraines, the pressure fell about 0.12 inHg over 12 hours. "
            + "The temperature dropped about 9 °F around 2 of them."

        let actual = InsightsCopy.summary(around, kind: .migraine, units: units)

        #expect(actual == expected)
    }

    // One headache, in metric units: the low reached without the fall shared, at the person's lows
    // but not the week's lowest, then the humidity alone; a low neither says only where it went.
    @Test(arguments: [
        (1, "one of your lowest readings (about 1004 hPa)"), (0, "about 1004 hPa")
    ] as [(Int, String)])
    func theSummaryOpensOnOneEpisodeAndSaysHowTheLowStood(belowTenthPercentile: Int, reached: String) {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let start = Date(timeIntervalSince1970: 1_797_718_200)
        let around = WeatherAround(
            episodes: [EpisodeWeather(start: start, pressure: 1_013, around: [], low: nil)],
            summary: WeatherSummary(
                starts: [start],
                changes: [SharedChange(change: .humidityRose, episodes: 1, typicalSize: 18, rate: BaseRate(ordinaryDays: 30,
                    exposedOrdinaryDays: 10))],
                together: nil,
                low: SharedLow(episodes: 1, typicalHours: 1, typicalLevel: 1_004, lowestOfWeek: 0, belowTenthPercentile: belowTenthPercentile),
                nearMiss: nil,
                checked: 20
            )
        )
        let expected = "Around your headache, the pressure kept falling for about 1 hour, to \(reached). The humidity rose about 18 points."

        let actual = InsightsCopy.summary(around, kind: .headache, units: units)

        #expect(actual == expected)
    }

    // Each sentence's qualifier by the rates of what it says: rare, common, and neither (a quarter
    // to half of the ordinary days); the part of the day is the episodes' when they share one, "days
    // at those hours" when they don't.
    @Test(arguments: [
        QualifierCase(0, 0, [1_797_718_200.0], "Around your migraine, the temperature dropped about 9 °F; that's unusual for your nights. "
            + "The humidity rose about 20 points; that's unusual for your nights."),
        QualifierCase(20, 20, [1_797_718_200], "Around your migraine, the temperature dropped about 9 °F; nights often cool like this too. "
            + "The humidity rose about 20 points; nights often turn damp like this too."),
        QualifierCase(10, 19, [1_797_718_200], "Around your migraine, the temperature dropped about 9 °F. The humidity rose about 20 points."),
        QualifierCase(20, 0, [1_797_718_200, 1_797_706_200],
            "Around both your migraines, the temperature dropped about 9 °F; days at those hours often "
            + "cool like this too. The humidity rose about 20 points; that's unusual for your days at those hours.")
    ])
    func eachSentenceSaysHowOrdinaryItsChangesAre(_ testCase: QualifierCase) {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let dates = testCase.starts.map { Date(timeIntervalSince1970: $0) }
        let temperatureRate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: testCase.temperatureExposed)
        let humidityRate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: testCase.humidityExposed)
        let around = WeatherAround(
            episodes: dates.map { EpisodeWeather(start: $0, pressure: 1_013, around: [], low: nil) },
            summary: WeatherSummary(
                starts: dates,
                changes: [
                    SharedChange(change: .temperatureFell, episodes: dates.count, typicalSize: -5, rate: temperatureRate),
                    SharedChange(change: .humidityRose, episodes: dates.count, typicalSize: 20, rate: humidityRate)
                ],
                together: nil,
                low: nil,
                nearMiss: nil,
                checked: 20
            )
        )

        let actual = InsightsCopy.summary(around, kind: .migraine, units: units)

        #expect(actual == testCase.expected)
    }

    // A sentence naming a common change and a rare one says both in one qualifier; three together
    // around fewer episodes than the first say how many.
    @Test func aSentenceOfACommonAndARareChangeSaysBoth() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let starts = [1_797_718_200, 1_797_458_400, 1_797_199_200].map { Date(timeIntervalSince1970: $0) }
        let around = WeatherAround(
            episodes: starts.map { EpisodeWeather(start: $0, pressure: 1_013, around: [], low: nil) },
            summary: WeatherSummary(
                starts: starts,
                changes: [
                    SharedChange(change: .pressureFell, episodes: 3, typicalSize: -4, rate: nil),
                    SharedChange(change: .temperatureFell, episodes: 3, typicalSize: -5, rate: BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 30)),
                    SharedChange(change: .humidityRose, episodes: 3, typicalSize: 20, rate: BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 2))
                ],
                together: 2,
                low: nil,
                nearMiss: nil,
                checked: 20
            )
        )
        let expected = "Around all 3 of your latest migraines, the pressure fell about 0.12 inHg over 12 hours. The temperature dropped "
            + "about 9 °F and the humidity rose about 20 points, all within the same 6 hours around 2 of them; nights often cool like "
            + "this too, but seldom turn damp like this."

        let actual = InsightsCopy.summary(around, kind: .migraine, units: units)

        #expect(actual == expected)
    }

    // Nothing shared: the summary still says something, naming only the parts the history holds a
    // change of around an episode; with none, or no episode at all, there is no summary and no draft.
    @Test func aSummaryOfNothingSharedNamesThePartsItReadAndOneOfNoneHasNoWords() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let starts = [Date(timeIntervalSince1970: 1_797_718_200), Date(timeIntervalSince1970: 1_797_286_800)]
        let summary = WeatherSummary(starts: starts, changes: [], together: nil, low: nil, nearMiss: nil, checked: 20)
        let read = WeatherAround(
            episodes: [
                EpisodeWeather(start: starts[0], pressure: 1_013, around: [QuantityChange(quantity: .pressure, change: 0.2, rate: nil)], low: nil),
                EpisodeWeather(start: starts[1], pressure: 1_013, around: [QuantityChange(quantity: .humidity, change: 1, rate: nil)], low: nil)
            ],
            summary: summary
        )
        let unread = WeatherAround(
            episodes: starts.map { EpisodeWeather(start: $0, pressure: 1_013, around: [], low: nil) },
            summary: summary
        )
        let withoutWeather = WeatherAround(episodes: [], summary: summary)
        let expected = "Around both your migraines, the pressure and the humidity didn't change much."

        let actual = InsightsCopy.summary(read, kind: .migraine, units: units)

        #expect(actual == expected)
        #expect(InsightsCopy.summary(unread, kind: .migraine, units: units) == nil)
        #expect(InsightsCopy.summary(withoutWeather, kind: .migraine, units: units) == nil)
        #expect(InsightsCopy.summaryDraft(withoutWeather, kind: .migraine, units: units) == nil)
    }

    // Nothing shared, each card's change hand-set: a part is steady only when every card shows it
    // under its smallest notable change, and the pressure only with no card's low a hectopascal or
    // more below; a rise around both (the pressure up 6 and 4 hPa, the temperature up 5 and 3 °C, the
    // humidity down 12 and 8 points) is said by its median; a part that rose around one and fell or
    // held around the other differed.
    @Test(arguments: [
        UnchangedCase([0.2, -0.5], [1, -1.5], [3, -2], [0, 0],
            "Around both your migraines, the pressure, the temperature, and the humidity didn't change much."),
        UnchangedCase([0.2, -0.5], [1, -1.5], [3, -2], [0, 1.2],
            "Around both your migraines, the temperature and the humidity didn't change much. The pressure differed from one migraine to the next."),
        UnchangedCase([6, 4], [5, 3], [-12, -8], [0, 0],
            "Around both your migraines, the pressure rose about 0.15 inHg, the temperature rose about 7 °F, and the humidity fell "
                + "about 10 points."),
        UnchangedCase([6, 0.5], [5, -3], [3, -2], [0, 0],
            "Around both your migraines, the humidity didn't change much. The pressure and the temperature differed from one migraine to the next."),
        UnchangedCase([6, 0.5], [5, 1], [12, -8], [0, 0], "Around both your migraines, the weather differed from one migraine to the next.")
    ])
    func aSummaryOfNothingSharedNeverClaimsACalmTheCardsContradict(_ testCase: UnchangedCase) {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let starts = [Date(timeIntervalSince1970: 1_797_718_200), Date(timeIntervalSince1970: 1_797_286_800)]
        let episodes = starts.indices.map { index in
            EpisodeWeather(
                start: starts[index],
                pressure: 1_013,
                around: [
                    QuantityChange(quantity: .pressure, change: testCase.pressure[index], rate: nil),
                    QuantityChange(quantity: .temperature, change: testCase.temperature[index], rate: nil),
                    QuantityChange(quantity: .humidity, change: testCase.humidity[index], rate: nil)
                ],
                low: LowAhead(
                    startLevel: 1_013, lowLevel: 1_013 - testCase.lowFall[index], hoursToLow: testCase.lowFall[index] > 0 ? 6 : 0, hoursKnown: 24,
                    roseAfter: true, isLowestOfWeek: false, isBelowTenthPercentile: false
                )
            )
        }
        let around = WeatherAround(
            episodes: episodes,
            summary: WeatherSummary(starts: starts, changes: [], together: nil, low: nil, nearMiss: nil, checked: 20)
        )

        let actual = InsightsCopy.summary(around, kind: .migraine, units: units)

        #expect(actual == testCase.expected)
    }

    // The draft a writer gets: each sentence a fact, the template the same sentences together, and
    // the template a version the draft accepts, so a writer that changes nothing keeps its words.
    @Test func theDraftHoldsEachSentenceAsAFactAndAcceptsItsTemplate() throws {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let starts = [Date(timeIntervalSince1970: 1_797_718_200), Date(timeIntervalSince1970: 1_797_286_800)]
        let around = WeatherAround(
            episodes: starts.map { EpisodeWeather(start: $0, pressure: 1_013, around: [], low: nil) },
            summary: WeatherSummary(
                starts: starts,
                changes: [
                    SharedChange(change: .pressureFell, episodes: 2, typicalSize: -5.8, rate: nil),
                    SharedChange(change: .temperatureFell, episodes: 2, typicalSize: -11, rate: BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 40))
                ],
                together: nil,
                low: SharedLow(episodes: 2, typicalHours: 15, typicalLevel: 1_004.05, lowestOfWeek: 2, belowTenthPercentile: 2),
                nearMiss: nil,
                checked: 21
            )
        )
        let expectedFacts = [
            "Around both your migraines, the pressure was falling and kept falling for about 15 hours, to the lowest of the week (about 29.65 inHg).",
            "The temperature dropped about 20 °F; nights often cool like this too."
        ]

        let actual = try #require(InsightsCopy.summaryDraft(around, kind: .migraine, units: units))

        #expect(actual.facts == expectedFacts)
        #expect(actual.template == expectedFacts.joined(separator: " "))
        #expect(actual.accepts(actual.template))
    }

    // A near miss names what it did instead: the pressure held near a level it hadn't fallen to, or
    // didn't do the same with no day after in the history; the temperature didn't drop as far; one
    // with no part matched whole says nothing.
    @Test(arguments: [
        NearMissCase(true, false, false, "On Dec 17 the temperature did the same, but the pressure held near 29.95 inHg, and no migraine came."),
        NearMissCase(true, false, true, "On Dec 17 the temperature did the same, but the pressure didn't do the same, and no migraine came."),
        NearMissCase(false, true, false, "On Dec 17 the pressure did the same, but the temperature didn't drop as far, and no migraine came."),
        NearMissCase(false, false, false, nil)
    ])
    func aNearMissSaysWhatTheDayDidInstead(_ testCase: NearMissCase) {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let start = Date(timeIntervalSince1970: 1_797_718_200)
        let matched: [WeatherChange] = (testCase.pressureMatched ? [.pressureFell] : []) + (testCase.temperatureMatched ? [.temperatureFell] : [])
        let around = WeatherAround(
            episodes: [EpisodeWeather(start: start, pressure: 1_013, around: [], low: nil)],
            summary: WeatherSummary(
                starts: [start],
                changes: [
                    SharedChange(change: .pressureFell, episodes: 1, typicalSize: -4, rate: nil),
                    SharedChange(change: .temperatureFell, episodes: 1, typicalSize: -5, rate: nil)
                ],
                together: nil,
                low: nil,
                nearMiss: NearMiss(
                    hour: Date(timeIntervalSince1970: 1_797_544_800),
                    matched: matched,
                    missed: [WeatherChange.pressureFell, .temperatureFell].filter { !matched.contains($0) },
                    matchedLow: nil,
                    low: testCase.noLow ? nil : LowAhead(
                        startLevel: 1_014.17, lowLevel: 1_014.17, hoursToLow: 0, hoursKnown: 24, roseAfter: true, isLowestOfWeek: false,
                            isBelowTenthPercentile: false
                    ),
                    fellBefore: false
                ),
                checked: 20
            )
        )
        let opening = "Around your migraine, the pressure fell about 0.12 inHg over 12 hours. The temperature dropped about 9 °F."

        let actual = InsightsCopy.summary(around, kind: .migraine, units: units)

        #expect(actual == ([opening] + [testCase.expected].compactMap(\.self)).joined(separator: " "))
    }

    // A card's lines: the day and time logged; the pressure then and which way it went; each change
    // around the logged time over its span, a steady one in a word; each with its spoken twin, signs
    // and hours spelled out.
    @Test func aCardSaysWhenItWasLoggedThePressureAndEachChangeAroundIt() throws {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
            pressure: 1_013.5,
            around: [
                QuantityChange(quantity: .pressure, change: -1.7, rate: nil),
                QuantityChange(quantity: .temperature, change: -12.2, rate: nil),
                QuantityChange(quantity: .humidity, change: 2, rate: nil)
            ],
            low: nil
        )
        let expectedAround = CardLine(
            text: "Around it: pressure −0.05 inHg (12 h) · temperature −22 °F (6 h) · humidity steady (6 h)",
            spoken: "Around it: pressure minus 0.05 inches of mercury over 12 hours, temperature minus 22 degrees Fahrenheit over 6 hours, "
                + "humidity steady over 6 hours"
        )
        let expectedPressure = CardLine(text: "Pressure 29.93 inHg, falling", spoken: "Pressure 29.93 inches of mercury, falling")

        let actual = try #require(InsightsCopy.aroundLine(weather, units: units))

        #expect(actual == expectedAround)
        #expect(InsightsCopy.pressureLine(weather, units: units) == expectedPressure)
        #expect(InsightsCopy.episodeHeading(weather.start, units: units) == "Dec 19, logged 10:10\u{202F}PM")
    }

    // Which way the pressure went by its largest change around the logged time: falling, rising,
    // steady under a hectopascal, nothing without one; and no line of changes with none at all.
    @Test(arguments: [
        (Optional(-1.0), "Pressure 1013 hPa, falling"), (1, "Pressure 1013 hPa, rising"), (0.99, "Pressure 1013 hPa, steady"), (nil,
            "Pressure 1013 hPa")
    ])
    func thePressureLineSaysWhichWayItWasGoing(change: Double?, expected: String) {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
            pressure: 1_013,
            around: change.map { [QuantityChange(quantity: .pressure, change: $0, rate: nil)] } ?? [],
            low: nil
        )

        let actual = InsightsCopy.pressureLine(weather, units: units).text

        #expect(actual == expected)
        #expect((InsightsCopy.aroundLine(weather, units: units) == nil) == (change == nil))
    }

    // The day after: where the pressure bottomed out, the week's lowest or one of the person's
    // lowest once settled, "so far" before; no lower, or none so far.
    @Test(arguments: [
        NextDayLineCase(15, 24, true, true, false, "Next day: low 29.66 inHg 15 h later, the week's lowest"),
        NextDayLineCase(1, 24, true, false, true, "Next day: low 29.66 inHg 1 h later, one of your lowest"),
        NextDayLineCase(5, 5, false, true, false, "Next day: low so far 29.66 inHg 5 h later"),
        NextDayLineCase(0, 24, true, false, false, "Next day: no lower"),
        NextDayLineCase(0, 3, false, false, false, "Next day: no lower so far")
    ])
    func theNextDayLineSaysWhereThePressureWent(_ testCase: NextDayLineCase) {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
            pressure: 1_013.5,
            around: [],
            low: LowAhead(
                startLevel: 1_013.5,
                lowLevel: testCase.hoursToLow == 0 ? 1_013.5 : 1_004.4,
                hoursToLow: testCase.hoursToLow,
                hoursKnown: testCase.hoursKnown,
                roseAfter: testCase.roseAfter,
                isLowestOfWeek: testCase.lowestOfWeek,
                isBelowTenthPercentile: testCase.belowTenth
            )
        )

        let actual = InsightsCopy.nextDayLine(weather, units: units).text

        #expect(actual == testCase.expected)
    }

    // Before the history reaches the day after, the line says so, and says it the same to VoiceOver;
    // a settled low's hours are spelled out.
    @Test func theNextDayLineSaysNotInYetAndSpellsOutItsHours() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let start = Date(timeIntervalSince1970: 1_797_718_200)
        let empty = EpisodeWeather(start: start, pressure: 1_013.5, around: [], low: nil)
        let settled = EpisodeWeather(
            start: start,
            pressure: 1_013.5,
            around: [],
            low: LowAhead(
                startLevel: 1_013.5, lowLevel: 1_004.4, hoursToLow: 15, hoursKnown: 24, roseAfter: true, isLowestOfWeek: true,
                    isBelowTenthPercentile: true
            )
        )
        let expectedEmpty = CardLine(text: "Next day: not in yet", spoken: "Next day: not in yet")
        let expectedSpoken: String = "Next day: low 29.66 inches of mercury 15 hours later, the week's lowest"

        let actual = InsightsCopy.nextDayLine(empty, units: units)

        #expect(actual == expectedEmpty)
        #expect(InsightsCopy.nextDayLine(settled, units: units).spoken == expectedSpoken)
    }

    // The rarity line names the rarest change and how seldom ordinary days at that part of the day
    // matched it: none of them, almost none below 1 in 50, else about 1 in N; nothing rare, no line.
    @Test(arguments: [
        RarityCase(WeatherQuantity.temperature, -12.0, 0, "None of your 40 ordinary nights saw the temperature drop this far."),
        RarityCase(.humidity, 30, 1, "Only about 1 in 40 of your ordinary nights saw the humidity rise this far."),
        RarityCase(.pressure, -5, 5, "Only about 1 in 8 of your ordinary nights saw the pressure fall this far."),
        RarityCase(.pressure, -5, 10, nil)
    ])
    func theRarityLineSaysHowSeldomOrdinaryDaysMatchedTheRarest(_ testCase: RarityCase) {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let rarest = QuantityChange(quantity: testCase.quantity, change: testCase.change, rate: BaseRate(ordinaryDays: 40,
            exposedOrdinaryDays: testCase.exposed))
        let weather = EpisodeWeather(start: Date(timeIntervalSince1970: 1_797_718_200), pressure: 1_013, around: [rarest], low: nil)

        let actual = InsightsCopy.rarityLine(weather, units: units)

        #expect(actual == testCase.expected)
    }

    // Almost none below 1 in 50 of the days; the part of the day by the logged hour: mornings from
    // 5:00, afternoons from noon, evenings from 17:00, nights from 21:00 to 4:59.
    @Test(arguments: [
        (4, "nights"), (5, "mornings"), (11, "mornings"), (12, "afternoons"), (16, "afternoons"), (17, "evenings"), (20, "evenings"), (21, "nights")
    ])
    func theRarityLineNamesThePartOfTheDay(hour: Int, part: String) {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let start = Date(timeIntervalSince1970: 1_797_638_400 + Double(hour) * 3_600)
        let weather = EpisodeWeather(
            start: start,
            pressure: 1_013,
            around: [QuantityChange(quantity: .temperature, change: -6, rate: BaseRate(ordinaryDays: 60, exposedOrdinaryDays: 1))],
            low: nil
        )
        let expected = "Almost none of your ordinary \(part) saw the temperature drop this far."

        let actual = InsightsCopy.rarityLine(weather, units: units)

        #expect(actual == expected)
    }

    // None of the words claims a cause or names an aura, or says when pain can start: not everyone
    // has auras, and the screen shows what came before, not why.
    @Test func theWeatherWordsClaimNoCauseAndNameNoAura() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let start = Date(timeIntervalSince1970: 1_797_718_200)
        let rate = BaseRate(ordinaryDays: 40, exposedOrdinaryDays: 1)
        let forbidden = ["cause", "trigger", "because", "aura", "pain can start"]
        let weather = EpisodeWeather(
            start: start,
            pressure: 1_013,
            around: WeatherQuantity.allCases.map { QuantityChange(quantity: $0, change: -6, rate: rate) },
            low: LowAhead(startLevel: 1_013, lowLevel: 1_004, hoursToLow: 15, hoursKnown: 24, roseAfter: true, isLowestOfWeek: true,
                isBelowTenthPercentile: true)
        )
        let around = WeatherAround(
            episodes: [weather],
            summary: WeatherSummary(
                starts: [start],
                changes: WeatherChange.allCases.map { SharedChange(change: $0, episodes: 1, typicalSize: $0 == .humidityRose ? 20 : -6, rate: rate) },
                together: 1,
                low: SharedLow(episodes: 1, typicalHours: 15, typicalLevel: 1_004, lowestOfWeek: 1, belowTenthPercentile: 1),
                nearMiss: nil,
                checked: 26
            )
        )
        let lines = [InsightsCopy.pressureLine(weather, units: units), InsightsCopy.aroundLine(weather, units: units),
            InsightsCopy.nextDayLine(weather, units: units)]
            .compactMap(\.self)
        let words = [
            InsightsCopy.summary(around, kind: .migraine, units: units) ?? "",
            InsightsCopy.nothingUnusual(checked: 26, episodes: 1, kind: .migraine),
            InsightsCopy.nothingUnusual(checked: 0, episodes: 1, kind: .migraine),
            InsightsCopy.windowNote,
            InsightsCopy.rarityLine(weather, units: units) ?? "",
            InsightsCopy.episodeHeading(start, units: units)
        ] + lines.flatMap { [$0.text, $0.spoken] }

        for phrase in words.map({ $0.lowercased() }) {
            #expect(!forbidden.contains { phrase.contains($0) }, "\(phrase)")
        }
    }
}

/// One case of `eachSentenceSaysHowOrdinaryItsChangesAre`, its arguments.
struct QualifierCase: Sendable {
    let temperatureExposed: Int
    let humidityExposed: Int
    let starts: [Double]
    let expected: String

    init(_ temperatureExposed: Int, _ humidityExposed: Int, _ starts: [Double], _ expected: String) {
        self.temperatureExposed = temperatureExposed
        self.humidityExposed = humidityExposed
        self.starts = starts
        self.expected = expected
    }
}

/// One case of `aNearMissSaysWhatTheDayDidInstead`, its arguments.
struct NearMissCase: Sendable {
    let temperatureMatched: Bool
    let pressureMatched: Bool
    let noLow: Bool
    let expected: String?

    init(_ temperatureMatched: Bool, _ pressureMatched: Bool, _ noLow: Bool, _ expected: String?) {
        self.temperatureMatched = temperatureMatched
        self.pressureMatched = pressureMatched
        self.noLow = noLow
        self.expected = expected
    }
}

/// One case of `theNextDayLineSaysWhereThePressureWent`, its arguments.
struct NextDayLineCase: Sendable {
    let hoursToLow: Int
    let hoursKnown: Int
    let roseAfter: Bool
    let lowestOfWeek: Bool
    let belowTenth: Bool
    let expected: String

    init(_ hoursToLow: Int, _ hoursKnown: Int, _ roseAfter: Bool, _ lowestOfWeek: Bool, _ belowTenth: Bool, _ expected: String) {
        self.hoursToLow = hoursToLow
        self.hoursKnown = hoursKnown
        self.roseAfter = roseAfter
        self.lowestOfWeek = lowestOfWeek
        self.belowTenth = belowTenth
        self.expected = expected
    }
}

/// One case of `theRarityLineSaysHowSeldomOrdinaryDaysMatchedTheRarest`, its arguments.
struct RarityCase: Sendable {
    let quantity: WeatherQuantity
    let change: Double
    let exposed: Int
    let expected: String?

    init(_ quantity: WeatherQuantity, _ change: Double, _ exposed: Int, _ expected: String?) {
        self.quantity = quantity
        self.change = change
        self.exposed = exposed
        self.expected = expected
    }
}

/// One case of `aSummaryOfNothingSharedNeverClaimsACalmTheCardsContradict`, its arguments: each
/// card's change of each part, and how far each card's low fell, in hPa.
struct UnchangedCase: Sendable {
    let pressure: [Double]
    let temperature: [Double]
    let humidity: [Double]
    let lowFall: [Double]
    let expected: String

    init(_ pressure: [Double], _ temperature: [Double], _ humidity: [Double], _ lowFall: [Double], _ expected: String) {
        self.pressure = pressure
        self.temperature = temperature
        self.humidity = humidity
        self.lowFall = lowFall
        self.expected = expected
    }
}
