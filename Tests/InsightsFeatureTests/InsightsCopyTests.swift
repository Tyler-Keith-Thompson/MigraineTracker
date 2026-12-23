import Foundation
import InsightsModule
import MigraineLog
import PressureUnits
import Testing
import TrainingSetModule
@testable import InsightsFeature

// The screen's words: none claims a cause, the note says what the patterns aren't, and every
// threshold is written in the person's units. A pattern's whole sentence is pinned by the view
// tests, over a history worked out to give one; here, every event's phrase, which those can't all
// reach. Each test is self-contained.
@Suite("InsightsFeature: the words")
struct InsightsCopyTests {
    // "Cause", "caused", "trigger", "triggered", "because": words that would say an event set the pain
    // off, which a case-crossover can't show. The note, which says these are patterns, not causes, is
    // the one place "cause" may appear, and isn't checked here.
    @Test(arguments: PressureUnit.allCases, TemperatureUnit.allCases)
    func noEventClaimsACause(pressureUnit: PressureUnit, temperatureUnit: TemperatureUnit) {
        let units = InsightUnits(
            pressureUnit: pressureUnit,
            temperatureUnit: temperatureUnit,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )
        let forbidden = ["cause", "trigger", "because"]

        let actual = Exposure.allCases.flatMap { [InsightsCopy.event($0, units: units), InsightsCopy.occurrence($0, units: units)] }
            .map { $0.lowercased() }

        for phrase in actual {
            #expect(!forbidden.contains { phrase.contains($0) }, "\(phrase)")
        }
    }

    @Test func theScreensOtherWordsClaimNoCause() throws {
        let forbidden = ["cause", "trigger", "because"]
        let words = [
            InsightsCopy.title,
            InsightsCopy.loading,
            InsightsCopy.failed,
            InsightsCopy.notedHeading,
            InsightsCopy.waiting(
                EpisodeCounts(
                    usable: 1, awaitingWeekAfter: [Date(timeIntervalSince1970: 1_797_349_920)], withoutWeather: 1, incomparable: 0, crowded: 0
                ),
                logged: 3,
                kind: .migraine,
                units: InsightUnits(
                    pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"),
                    calendar: Calendar(identifier: .gregorian)
                )
            ).joined(separator: " "),
            InsightsCopy.latestHeading(.migraine, episodes: 3),
            InsightsCopy.nothingUnusual(checked: 26, episodes: 2, kind: .migraine),
            InsightsCopy.baseRate(BaseRate(ordinaryDays: 100, exposedOrdinaryDays: 10), episodes: 1),
            InsightsCopy.certainty(.tooEarlyToTell, episodes: 1, kind: .migraine),
            InsightsCopy.certainty(.tooEarlyToTell, episodes: 3, kind: .migraine),
            InsightsCopy.checked(19, standingOut: 2, kind: .migraine),
            InsightsCopy.checked(0, standingOut: 0, kind: .migraine),
            InsightsCopy.certainty(.earlySign, episodes: 5, kind: .migraine),
            InsightsCopy.certainty(.someEvidence, episodes: 10, kind: .migraine),
            InsightsCopy.certainty(.strongPattern, episodes: 20, kind: .migraine),
            InsightsCopy.noted(TriggerCount(trigger: .listed(.stress), episodes: 2), of: 5, kind: .migraine),
            InsightsCopy.noted(TriggerCount(trigger: .named(try TriggerName("Hunger")), episodes: 1), of: 1, kind: .headache)
        ].map { $0.lowercased() }

        for phrase in words {
            #expect(!forbidden.contains { phrase.contains($0) }, "\(phrase)")
        }
    }

    @Test func theNoteSaysTheseArePatternsAndNotMedicalAdvice() {
        let expected = "These are patterns, not causes. With few episodes, some can be chance. "
            + "This isn't medical advice: share it with your doctor."

        let actual = InsightsCopy.note

        #expect(actual == expected)
    }

    // The line under the title says the two things that must never be missed; the notes behind its
    // button open on the note in full, then say how the counts are worked out.
    @Test func theShortNoteLeadsAndTheMethodNotesOpenOnTheFullNote() {
        let expectedShortNote = "Patterns, not causes. Not medical advice."
        let expectedNotes = [
            "These are patterns, not causes. With few episodes, some can be chance. This isn't medical advice: share it with your doctor.",
            "Patterns compare each episode's hour with the same hour and weekday 1 to 4 weeks before and after it, leaving out weeks "
                + "within a day of another episode or before you started logging, so an episode counts once the weeks after it are in.",
            "Your latest episodes are compared with your ordinary days in the 90 days before them, leaving out days within a day of another "
                + "episode.",
            "Each change is the biggest up to 8 hours after the logged time; the low looks a day ahead."
        ]

        let actual = (InsightsCopy.shortNote, InsightsCopy.methodNotes)

        #expect(actual.0 == expectedShortNote)
        #expect(actual.1 == expectedNotes)
    }

    // Every reason at once still reads in three lines: the count, the reasons in one, the outcome.
    @Test func theWaitNeverRunsPastThreeLines() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let counts = (0 ... 1).flatMap { waiting in
            (0 ... 1).flatMap { withoutWeather in
                (0 ... 1).flatMap { crowded in
                    (0 ... 1).map { tooSoon in
                        EpisodeCounts(
                            usable: 1,
                            awaitingWeekAfter: Array(repeating: Date(timeIntervalSince1970: 1_798_365_600), count: waiting),
                            withoutWeather: withoutWeather,
                            incomparable: crowded + tooSoon + 1,
                            crowded: crowded,
                            tooSoonAfterLoggingBegan: tooSoon
                        )
                    }
                }
            }
        }
        let expectedMost = 3

        let actual = counts.map { InsightsCopy.waiting($0, logged: 6, kind: .migraine, units: units).count }

        #expect(actual.allSatisfy { $0 <= expectedMost }, "\(actual)")
    }

    @Test func checkedThingsAreCountedInWords() {
        let expected = [
            "Checked 19 things; 2 stood out.",
            "Checked 19 things; none stood out yet.",
            "Checked 1 thing; 1 stood out.",
            "Nothing to compare yet: Headfront has no weather from around your episodes of back pain."
        ]

        let actual = [
            InsightsCopy.checked(19, standingOut: 2, kind: .migraine),
            InsightsCopy.checked(19, standingOut: 0, kind: .migraine),
            InsightsCopy.checked(1, standingOut: 1, kind: .migraine),
            InsightsCopy.checked(0, standingOut: 0, kind: .backPain)
        ]

        #expect(actual == expected)
    }

    @Test func aTriggerNotedIsCountedAgainstTheEpisodes() throws {
        let expected = [
            "Before 6 of your 10 migraines, you noted poor sleep.",
            "Before 2 of your 3 episodes of joint pain, you noted Hunger.",
            "Before your headache, you noted stress."
        ]

        let actual = [
            InsightsCopy.noted(TriggerCount(trigger: .listed(.poorSleep), episodes: 6), of: 10, kind: .migraine),
            InsightsCopy.noted(TriggerCount(trigger: .named(try TriggerName("Hunger")), episodes: 2), of: 3, kind: .jointPain(nil)),
            InsightsCopy.noted(TriggerCount(trigger: .listed(.stress), episodes: 1), of: 1, kind: .headache)
        ]

        #expect(actual == expected)
    }

    // Customary units with Fahrenheit, as the United States measures; metric with Celsius. A
    // temperature's change converts as a change: 5 °C of it is 9 °F, not 41.
    @Test func thresholdsAreWrittenInThePersonsUnits() {
        let customary = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )
        let metric = InsightUnits(
            pressureUnit: .hectopascals,
            temperatureUnit: .celsius,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )
        let expected = ["0.18 inHg", "0.09 inHg", "9 °F", "12 mph", "0.4 in", "1,640 ft", "6 hPa", "3 hPa", "5 °C", "20 km/h", "10 mm", "500 m"]

        let actual = [
            customary.pressure(6), customary.pressure(3), customary.temperatureChange(5),
            customary.speed(20), customary.rain(10), customary.height(500),
            metric.pressure(6), metric.pressure(3), metric.temperatureChange(5), metric.speed(20), metric.rain(10), metric.height(500)
        ]

        #expect(actual == expected)
    }

    @Test func everyEventIsWrittenWithItsThreshold() {
        let units = InsightUnits(
            pressureUnit: .hectopascals,
            temperatureUnit: .celsius,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )
        let expected = [
            "after the pressure fell 6 hPa or more over a day",
            "after the pressure rose 6 hPa or more over a day",
            "after the pressure fell 3 hPa or more in 3 hours",
            "after the barometer reading fell 3 hPa or more in 3 hours",
            "after the barometer reading rose 3 hPa or more in 3 hours",
            "after the temperature rose 5 °C or more over a day",
            "after the temperature fell 5 °C or more over a day",
            "after the humidity rose 20 points or more over a day",
            "after the wind's gusts picked up by 20 km/h or more over 12 hours",
            "after 10 mm or more of rain or snow fell over a day",
            "when the air quality index was 101 or more",
            "when fine particles (PM2.5) were at 35.5 µg/m³ or more",
            "when ozone was at 140 µg/m³ or more",
            "when pollen was at 50 grains per cubic meter or more",
            "after travel moved your time zone by 2 hours or more over 3 days",
            "after you went up or down 500 m or more in a day",
            "on days with 6 hours or more booked in your calendar",
            "the day before 6 hours or more booked in your calendar",
            "on public holidays",
            "after your last sleep lasted under 6 hours",
            "when your heart rate variability was 20% or more below your usual",
            "when your resting heart rate was 5 beats a minute or more above your usual",
            "when your wrist temperature was 0.5 °C or more above your usual",
            "after you had 3 or more alcoholic drinks in a day",
            "after you had 200 mg or more of caffeine above your usual in a day",
            "after you took half your usual steps or fewer in a day",
            "on days of your period",
            "after you went to bed 1.5 hours or more later than usual",
            "after you woke 1.5 hours or more later than usual",
            "after your deep sleep was 30% or more below your usual",
            "after your breathing disturbances in sleep were 5 an hour or more above your usual",
            "after you had 1,000 mg or more of sodium above your usual in a day",
            "after you had 50 g or more of sugar above your usual in a day",
            "after 6 hours or more had passed in the daytime since you last logged food",
            "after you had half your usual water or less in a day",
            "when your systolic blood pressure was 10 mmHg or more above your usual",
            "when your blood glucose was under 70 mg/dL",
            "after you had a high heart rate notification in a day",
            "after your headphones averaged 80 decibels or more over a day",
            "after the UV index you were out in reached 6 or more",
            "within 2 days of a positive ovulation test",
            "after you noted fatigue, mood or appetite changes, nausea or aches in a day"
        ]

        let actual = Exposure.allCases.map { InsightsCopy.event($0, units: units) }

        #expect(actual == expected)
    }

    // An early look's event in a clause of its own, in the past, as "Before your migraine on Dec 18,"
    // leads into.
    @Test func everyEventIsWrittenAsAClauseWithItsThreshold() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian)
        )
        let expected = [
            "the pressure fell 6 hPa or more over a day",
            "the pressure rose 6 hPa or more over a day",
            "the pressure fell 3 hPa or more in 3 hours",
            "the barometer reading fell 3 hPa or more in 3 hours",
            "the barometer reading rose 3 hPa or more in 3 hours",
            "the temperature rose 5 °C or more over a day",
            "the temperature fell 5 °C or more over a day",
            "the humidity rose 20 points or more over a day",
            "the wind's gusts picked up by 20 km/h or more over 12 hours",
            "10 mm or more of rain or snow fell over a day",
            "the air quality index was 101 or more",
            "fine particles (PM2.5) were at 35.5 µg/m³ or more",
            "ozone was at 140 µg/m³ or more",
            "pollen was at 50 grains per cubic meter or more",
            "travel moved your time zone by 2 hours or more over 3 days",
            "you went up or down 500 m or more in a day",
            "the day had 6 hours or more booked in your calendar",
            "the next day had 6 hours or more booked in your calendar",
            "it was a public holiday",
            "your last sleep lasted under 6 hours",
            "your heart rate variability was 20% or more below your usual",
            "your resting heart rate was 5 beats a minute or more above your usual",
            "your wrist temperature was 0.5 °C or more above your usual",
            "you had 3 or more alcoholic drinks in a day",
            "you had 200 mg or more of caffeine above your usual in a day",
            "you took half your usual steps or fewer in a day",
            "it was a day of your period",
            "you went to bed 1.5 hours or more later than usual",
            "you woke 1.5 hours or more later than usual",
            "your deep sleep was 30% or more below your usual",
            "your breathing disturbances in sleep were 5 an hour or more above your usual",
            "you had 1,000 mg or more of sodium above your usual in a day",
            "you had 50 g or more of sugar above your usual in a day",
            "6 hours or more had passed in the daytime since you last logged food",
            "you had half your usual water or less in a day",
            "your systolic blood pressure was 10 mmHg or more above your usual",
            "your blood glucose was under 70 mg/dL",
            "you had a high heart rate notification in a day",
            "your headphones averaged 80 decibels or more over a day",
            "the UV index you were out in reached 6 or more",
            "an ovulation test was positive within 2 days",
            "you noted fatigue, mood or appetite changes, nausea or aches in a day"
        ]

        let actual = Exposure.allCases.map { InsightsCopy.occurrence($0, units: units) }

        #expect(actual == expected)
    }

    // The words say what came before and nothing about what to do: no advice to sleep, drink or move
    // more or less. The note under the title sends the person to their doctor.
    @Test(arguments: TemperatureUnit.allCases)
    func noHealthEventGivesAdvice(temperatureUnit: TemperatureUnit) {
        let units = InsightUnits(
            pressureUnit: .hectopascals,
            temperatureUnit: temperatureUnit,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )
        let forbidden = ["should", "try", "avoid", "cut", "reduce", "limit", "consider", "need", "must", "cause", "trigger", "because"]

        let actual = Exposure.allCases.filter { $0.source == .health }
            .flatMap { [InsightsCopy.event($0, units: units), InsightsCopy.occurrence($0, units: units)] }
            .map { $0.lowercased() }

        for phrase in actual {
            #expect(!forbidden.contains { phrase.contains($0) }, "\(phrase)")
        }
    }

    // A change of wrist temperature is a change, so half a degree Celsius is 0.9 of Fahrenheit.
    @Test func theWristTemperatureIsWrittenInThePersonsUnit() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian)
        )
        let expected = "your wrist temperature was 0.9 °F or more above your usual"

        let actual = InsightsCopy.occurrence(.raisedWristTemperature, units: units)

        #expect(actual == expected)
    }

    // "1 in N" to the nearest whole number from a quarter down to 1 in 50; "rarely" below; and
    // never before, said so, before "it" or "them" by how many episodes the look holds. 1 in 50
    // exactly is still a number.
    @Test func aBaseRateIsWrittenAsOneInN() {
        let expected = [
            "That happens on about 1 in 4 of your ordinary days.",
            "That happens on about 1 in 8 of your ordinary days.",
            "That happens on about 1 in 16 of your ordinary days.",
            "That happens on about 1 in 50 of your ordinary days.",
            "That rarely happens on your ordinary days.",
            "That hadn't happened on any of your ordinary days before it.",
            "That hadn't happened on any of your ordinary days before them.",
            "That happens on about 1 in 8 of your ordinary days."
        ]

        let actual = [
            InsightsCopy.baseRate(BaseRate(ordinaryDays: 100, exposedOrdinaryDays: 24), episodes: 1),
            InsightsCopy.baseRate(BaseRate(ordinaryDays: 708, exposedOrdinaryDays: 90), episodes: 1),
            InsightsCopy.baseRate(BaseRate(ordinaryDays: 729, exposedOrdinaryDays: 45), episodes: 1),
            InsightsCopy.baseRate(BaseRate(ordinaryDays: 500, exposedOrdinaryDays: 10), episodes: 1),
            InsightsCopy.baseRate(BaseRate(ordinaryDays: 501, exposedOrdinaryDays: 10), episodes: 1),
            InsightsCopy.baseRate(BaseRate(ordinaryDays: 500, exposedOrdinaryDays: 0), episodes: 1),
            InsightsCopy.baseRate(BaseRate(ordinaryDays: 500, exposedOrdinaryDays: 0), episodes: 3),
            InsightsCopy.baseRate(BaseRate(ordinaryDays: 708, exposedOrdinaryDays: 90), episodes: 3)
        ]

        #expect(actual == expected)
    }

    // The sign's whole sentence: the episode's day in the person's calendar, the event in their
    // units, its rate.
    @Test func anEarlySignNamesTheDayTheEventAndItsRate() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: calendar
        )
        // 03:00 UTC on 19 December 2026: still the 18th in New York.
        let start = Date(timeIntervalSince1970: 1_797_649_200)
        let sign = EarlySign(
            exposure: .weatherPressureFellOverDay, episodeStarts: [start], baseRate: BaseRate(ordinaryDays: 708, exposedOrdinaryDays: 90)
        )
        let look = EarlyLook(starts: [start], signs: [sign])
        let expected = "Before your migraine on Dec 18, the pressure fell 0.18 inHg or more over a day. "
            + "That happens on about 1 in 8 of your ordinary days."

        let actual = InsightsCopy.earlySign(sign, in: look, kind: .migraine, units: units)

        #expect(actual == expected)
    }

    // Over several episodes, a sign says how many of the latest it came before: all of them without
    // their days, some of them with the days of those it came before, in the person's calendar.
    @Test func aFlowDayBeforeAnEpisodeIsAnEarlySignInPlainWords() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let start = Date(timeIntervalSince1970: 1_797_649_200)
        let sign = EarlySign(exposure: .menstrualFlow, episodeStarts: [start], baseRate: BaseRate(ordinaryDays: 84, exposedOrdinaryDays: 15))
        let look = EarlyLook(starts: [start], signs: [sign])
        let expected = "Before your migraine on Dec 19, it was a day of your period. That happens on about 1 in 6 of your ordinary days."

        let actual = InsightsCopy.earlySign(sign, in: look, kind: .migraine, units: units)

        #expect(actual == expected)
    }

    // The Health detail's signs read as the others do, in the sentence an early look opens: the
    // prodrome's and the ovulation test's, with no number, and the sodium's, with its threshold.
    @Test func theHealthDetailsEarlySignsReadInPlainWords() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let start = Date(timeIntervalSince1970: 1_797_649_200)
        let rate = BaseRate(ordinaryDays: 84, exposedOrdinaryDays: 7)
        let exposures: [Exposure] = [.prodromeSymptoms, .positiveOvulationTest, .extraSodium]
        let expected = [
            "Before your migraine on Dec 19, you noted fatigue, mood or appetite changes, nausea or aches in a day. "
                + "That happens on about 1 in 12 of your ordinary days.",
            "Before your migraine on Dec 19, an ovulation test was positive within 2 days. That happens on about 1 in 12 of your ordinary days.",
            "Before your migraine on Dec 19, you had 1,000 mg or more of sodium above your usual in a day. "
                + "That happens on about 1 in 12 of your ordinary days."
        ]

        let actual = exposures.map { exposure in
            let sign = EarlySign(exposure: exposure, episodeStarts: [start], baseRate: rate)
            return InsightsCopy.earlySign(sign, in: EarlyLook(starts: [start], signs: [sign]), kind: .migraine, units: units)
        }

        #expect(actual == expected)
    }

    @Test func anEarlySignOverSeveralEpisodesCountsThem() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: calendar
        )
        // 03:00 UTC on 19, 17 and 15 December 2026: the 18th, 16th and 14th in New York.
        let starts = [0.0, 2, 4].map { Date(timeIntervalSince1970: 1_797_649_200 - $0 * 86_400) }
        let rate = BaseRate(ordinaryDays: 708, exposedOrdinaryDays: 90)
        let all = EarlySign(exposure: .weatherPressureFellOverDay, episodeStarts: starts, baseRate: rate)
        let some = EarlySign(exposure: .weatherPressureFellFast, episodeStarts: [starts[0], starts[2]], baseRate: rate)
        let one = EarlySign(exposure: .weatherPressureFellFast, episodeStarts: [starts[1]], baseRate: rate)
        let look = EarlyLook(starts: starts, signs: [all, some])
        let expected = [
            "Before 3 of your 3 latest migraines, the pressure fell 0.18 inHg or more over a day. "
                + "That happens on about 1 in 8 of your ordinary days.",
            "Before 2 of your 3 latest migraines (Dec 18 and Dec 14), the pressure fell 0.09 inHg or more in 3 hours. "
                + "That happens on about 1 in 8 of your ordinary days.",
            "Before 1 of your 3 latest episodes of joint pain (Dec 16), the pressure fell 0.09 inHg or more in 3 hours. "
                + "That happens on about 1 in 8 of your ordinary days.",
            "Before 2 of your 2 latest headaches, the pressure fell 0.18 inHg or more over a day. "
                + "That happens on about 1 in 8 of your ordinary days."
        ]

        let actual = [
            InsightsCopy.earlySign(all, in: look, kind: .migraine, units: units),
            InsightsCopy.earlySign(some, in: look, kind: .migraine, units: units),
            InsightsCopy.earlySign(one, in: look, kind: .jointPain(nil), units: units),
            InsightsCopy.earlySign(
                EarlySign(exposure: .weatherPressureFellOverDay, episodeStarts: Array(starts.prefix(2)), baseRate: rate),
                in: EarlyLook(starts: Array(starts.prefix(2)), signs: []),
                kind: .headache,
                units: units
            )
        ]

        #expect(actual == expected)
    }

    // Nothing unusual: how many things were checked, before this episode or these; with none checked,
    // that it needs more days rather than "Checked 0 things".
    @Test func nothingUnusualSaysHowManyThingsWereChecked() {
        let expected = [
            "Checked 30 things; none were unusual for you before these migraines.",
            "Checked 1 thing; none were unusual for you before this migraine.",
            "Checked 12 things; none were unusual for you before these episodes of back pain.",
            "Checked 12 things; none were unusual for you before this episode of back pain.",
            "Headfront needs a few more days of logging to compare this migraine with your ordinary days.",
            "Headfront needs a few more days of logging to compare these episodes of back pain with your ordinary days."
        ]

        let actual = [
            InsightsCopy.nothingUnusual(checked: 30, episodes: 2, kind: .migraine),
            InsightsCopy.nothingUnusual(checked: 1, episodes: 1, kind: .migraine),
            InsightsCopy.nothingUnusual(checked: 12, episodes: 3, kind: .backPain),
            InsightsCopy.nothingUnusual(checked: 12, episodes: 1, kind: .backPain),
            InsightsCopy.nothingUnusual(checked: 0, episodes: 1, kind: .migraine),
            InsightsCopy.nothingUnusual(checked: 0, episodes: 2, kind: .backPain)
        ]

        #expect(actual == expected)
    }

    @Test func anEarlyLookIsTooEarlyToTellAndCountsItsEpisodes() {
        let expected = [
            "How sure: too early to tell; 1 migraine is not a pattern.",
            "How sure: too early to tell; 1 episode of joint pain is not a pattern.",
            "How sure: too early to tell; 3 migraines are not a pattern yet.",
            "How sure: too early to tell; 2 episodes of joint pain are not a pattern yet."
        ]

        let actual = [
            InsightsCopy.certainty(.tooEarlyToTell, episodes: 1, kind: .migraine),
            InsightsCopy.certainty(.tooEarlyToTell, episodes: 1, kind: .jointPain(nil)),
            InsightsCopy.certainty(.tooEarlyToTell, episodes: 3, kind: .migraine),
            InsightsCopy.certainty(.tooEarlyToTell, episodes: 2, kind: .jointPain(nil))
        ]

        #expect(actual == expected)
    }

    // Until five can be compared, three short lines: how many are logged, why some wait, and when
    // patterns can start or how many more to log; with none logged, how many to log; with one, "it",
    // not a count.
    @Test func theWaitSaysWhyEpisodesDontCountYet() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        // 27 December 2026, 10:00 UTC, and the four days before it.
        let last = Date(timeIntervalSince1970: 1_798_365_600)
        let waiting = (0 ..< 4).map { last.addingTimeInterval(-Double($0) * 86_400) }
        let expected: [[String]] = [
            [
                "Log 5 migraines and Headfront will start looking for patterns."
            ],
            [
                "You've logged 6 migraines; 1 can be compared so far.",
                "4 wait for the weeks after them; 1 has no weather from when it started.",
                "Patterns can start on Dec 27."
            ],
            [
                "You've logged 2 headaches.",
                "2 wait for the weeks after them.",
                "Log 3 more headaches and Headfront will start looking for patterns."
            ],
            [
                "You've logged 1 migraine.",
                "It waits for the weeks after it.",
                "Log 4 more migraines and Headfront will start looking for patterns."
            ],
            [
                "You've logged 1 episode of back pain.",
                "It has no weather from when it started.",
                "Log 5 more episodes of back pain and Headfront will start looking for patterns."
            ],
            [
                "You've logged 3 migraines.",
                "3 have no weather from when they started.",
                "Log 5 more migraines and Headfront will start looking for patterns."
            ]
        ]

        let actual = [
            InsightsCopy.waiting(
                EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 0, crowded: 0),
                logged: 0,
                kind: .migraine,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 1, awaitingWeekAfter: waiting, withoutWeather: 1, incomparable: 0, crowded: 0),
                logged: 6,
                kind: .migraine,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 0, awaitingWeekAfter: Array(waiting.prefix(2)), withoutWeather: 0, incomparable: 0, crowded: 0),
                logged: 2,
                kind: .headache,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 0, awaitingWeekAfter: [last], withoutWeather: 0, incomparable: 0, crowded: 0),
                logged: 1,
                kind: .migraine,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 1, incomparable: 0, crowded: 0),
                logged: 1,
                kind: .backPain,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 3, incomparable: 0, crowded: 0),
                logged: 3,
                kind: .migraine,
                units: units
            )
        ]

        #expect(actual == expected)
    }

    // Episodes whose weeks before came before the person began logging are counted and explained,
    // apart from those with no weather around them: every one, one alone, or some of them.
    @Test func episodesTooSoonAfterLoggingBeganAreCountedAndExplained() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let expected: [[String]] = [
            [
                "You've logged 2 migraines.",
                "2 came too soon after you started logging.",
                "Log 5 more migraines and Headfront will start looking for patterns."
            ],
            [
                "You've logged 1 migraine.",
                "It came too soon after you started logging.",
                "Log 5 more migraines and Headfront will start looking for patterns."
            ],
            [
                "You've logged 4 migraines; 1 can be compared so far.",
                "2 came too soon after you started logging; 1 has no weather from the weeks around it.",
                "Log 4 more migraines and Headfront will start looking for patterns."
            ]
        ]

        let actual = [
            InsightsCopy.waiting(
                EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 2, crowded: 0, tooSoonAfterLoggingBegan: 2),
                logged: 2,
                kind: .migraine,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 1, crowded: 0, tooSoonAfterLoggingBegan: 1),
                logged: 1,
                kind: .migraine,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 1, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 3, crowded: 0, tooSoonAfterLoggingBegan: 2),
                logged: 4,
                kind: .migraine,
                units: units
            )
        ]

        #expect(actual == expected)
    }

    // Episodes that can never be compared are counted and explained: those too close to another
    // one, and those with no weather in the weeks around them. While crowding holds patterns back,
    // the words say what Headfront needs rather than promising that logging more will start them;
    // with only gaps in the weather, logging more still can.
    @Test func episodesThatCantBeComparedAreCountedAndExplained() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        // 27 December 2026, 10:00 UTC.
        let last = Date(timeIntervalSince1970: 1_798_365_600)
        let expected: [[String]] = [
            [
                "You've logged 30 headaches; 2 can be compared so far.",
                "28 came too close to another one.",
                "Patterns need 3 more headaches with no other headache around the same time 1 to 4 weeks before and after."
            ],
            [
                "You've logged 4 migraines.",
                "4 came too close to another one.",
                "Patterns need 5 more migraines with no other migraine around the same time 1 to 4 weeks before and after."
            ],
            [
                "You've logged 3 migraines; 2 can be compared so far.",
                "1 has no weather from the weeks around it.",
                "Log 3 more migraines and Headfront will start looking for patterns."
            ],
            [
                "You've logged 1 episode of back pain.",
                "It has no weather from the weeks around it.",
                "Log 5 more episodes of back pain and Headfront will start looking for patterns."
            ],
            [
                "You've logged 8 migraines; 4 can be compared so far.",
                "1 waits for the weeks after it; 2 came too close to another one; 1 has no weather from the weeks around it.",
                "Patterns can start on Dec 27."
            ]
        ]

        let actual = [
            InsightsCopy.waiting(
                EpisodeCounts(usable: 2, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 28, crowded: 28),
                logged: 30,
                kind: .headache,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 4, crowded: 4),
                logged: 4,
                kind: .migraine,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 2, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 1, crowded: 0),
                logged: 3,
                kind: .migraine,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 0, awaitingWeekAfter: [], withoutWeather: 0, incomparable: 1, crowded: 0),
                logged: 1,
                kind: .backPain,
                units: units
            ),
            InsightsCopy.waiting(
                EpisodeCounts(usable: 4, awaitingWeekAfter: [last], withoutWeather: 0, incomparable: 3, crowded: 2),
                logged: 8,
                kind: .migraine,
                units: units
            )
        ]

        #expect(actual == expected)
    }

    // The day patterns can start is the person's day: 23:30 on 18 December in New York is 04:30 on
    // the 19th in UTC, and the words say the 18th.
    @Test func theDayPatternsStartIsThePersonsLocalDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let units = InsightUnits(pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: calendar)
        let start = Date(timeIntervalSince1970: 1_797_654_600)
        let counts = EpisodeCounts(usable: 4, awaitingWeekAfter: [start], withoutWeather: 0, incomparable: 0, crowded: 0)
        let expected = ["You've logged 5 migraines; 4 can be compared so far.", "1 waits for the weeks after it.", "Patterns can start on Dec 18."]

        let actual = InsightsCopy.waiting(counts, logged: 5, kind: .migraine, units: units)

        #expect(actual == expected)
    }

    // The heading over the early look: singular over one episode, plural over more.
    @Test func theLatestHeadingCountsTheEpisodesLookedAt() {
        let expected = ["Your latest migraine", "Your latest migraines", "Your latest joint pain", "Your latest episodes of joint pain"]

        let actual = [
            InsightsCopy.latestHeading(.migraine, episodes: 1),
            InsightsCopy.latestHeading(.migraine, episodes: 3),
            InsightsCopy.latestHeading(.jointPain(nil), episodes: 1),
            InsightsCopy.latestHeading(.jointPain(nil), episodes: 2)
        ]

        #expect(actual == expected)
    }
}
