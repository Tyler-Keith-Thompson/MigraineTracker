import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import MigrainePrediction

@Suite
struct MigrainePredictorTests {
    @Test func withNoMigraineLoggedNoModelIsFittedThoughTheExamplesCouldFitOne() {
        let examples = (0 ..< 240).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: -Double(hour % 6),
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour % 6 == 5
            )
        }
        let expected = MigrainePredictor.insufficientData(.migraines(remaining: 1))

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 0, loggingStart: Date(timeIntervalSince1970: 0))

        #expect(actual == expected)
    }

    @Test func fromTheFirstMigraineTheModelOfTheTrainableExamplesDecides() throws {
        let examples = (0 ..< 240).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: -Double(hour % 6),
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour >= 40 && hour < 64
            )
        }
        let start = Date(timeIntervalSince1970: 64 * 3_600)
        let expected = MigrainePredictor.bayesianLogisticRegression(
            try BayesianLogisticRegression(fitting: MigrainePredictor.trainable(examples, loggingStart: start))
        )

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 1, loggingStart: start)

        #expect(actual == expected)
    }

    // Criterion 1 of MT-160: one number of each group varies, and with 1, 29, 30 or 31 migraines
    // logged the same examples give the same model, which weighs every one of them.
    @Test(arguments: [1, 29, 30, 31])
    func fromItsFirstFitTheModelWeighsEveryGroupOfFeatures(migrainesLogged: Int) throws {
        func number(_ hour: Int, _ cycle: Int) -> Double { Double(hour * cycle % 13) }
        let examples = (0 ..< 240).map { (hour: Int) -> TrainingExample in
            func series(_ cycle: Int) -> TrainingExample.SeriesFeatures {
                .init(
                    level: 1_010, rateOfChange: nil, threeHourChange: number(hour, cycle), sixHourChange: nil, twelveHourChange: nil,
                    twentyFourHourChange: nil
                )
            }
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: TrainingExample.Features(
                    weather: series(1),
                    barometer: series(2),
                    conditions: .init(
                        relativeHumidity: .init(
                            threeHourChange: number(hour, 3), sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                        ),
                        precipitation: .init(
                            lastHour: number(hour, 4), threeHourTotal: nil, sixHourTotal: nil, twelveHourTotal: nil, twentyFourHourTotal: nil
                        )
                    ),
                    forecast: .init(pressureLow: .init(change: -number(hour, 5), hoursToLow: 3)),
                    airQuality: .init(ozone: .init(level: number(hour, 6), twentyFourHourChange: nil)),
                    time: .init(hourSine: number(hour, 7), hourCosine: 0, weekdaySine: 0, weekdayCosine: 0, isWeekend: false, isHoliday: nil),
                    daylight: .init(dayLengthInHours: number(hour, 8), sunrise: nil, sunset: nil, isSunUp: true),
                    travel: .init(elevationChangeOverDay: number(hour, 9)),
                    schedule: .init(today: .init(bookedHours: number(hour, 10), timedEvents: 0, allDayEvents: 0)),
                    health: .init(
                        sleepHours: number(hour, 11),
                        restingHeartRate: .init(level: number(hour, 12), twentyFourHourChange: nil),
                        steps: number(hour, 14),
                        caffeine: number(hour, 15),
                        daysSincePeriodStarted: number(hour, 16),
                        stateOfMindValence: number(hour, 17),
                        nausea: hour * 18 % 13,
                        scheduledDoses: hour * 19 % 13
                    ),
                    movement: .init(movement: number(hour, 20)),
                    log: .init(
                        own: .init(lastDay: hour * 21 % 13, lastWeek: 0, hoursSinceLatest: 168),
                        triggers: [.stress: hour * 22 % 13]
                    )
                ),
                label: hour % 6 == 5
            )
        }
        let expectedGroups = Set(FeatureGroup.columns)
        let expected = MigrainePredictor.bayesianLogisticRegression(try BayesianLogisticRegression(fitting: examples))

        let actual = MigrainePredictor(examples: examples, migrainesLogged: migrainesLogged, loggingStart: Date(timeIntervalSince1970: 0))

        #expect(actual == expected)
        guard case .bayesianLogisticRegression(let model) = actual else {
            Issue.record("Expected a fitted model, got \(actual)")
            return
        }
        let weighed = FeatureGroup.columns.indices.filter { model.scaler.varies[$0] }
        #expect(Set(weighed.map { FeatureGroup.columns[$0] }) == expectedGroups)
        #expect(weighed.count == expectedGroups.count)
        #expect(model.weights.count == expectedGroups.count + 1)
        #expect(model.weights.allSatisfy { $0 != 0 })
    }

    @Test func noHourBeforeAMigraineFitsNoModelAndSaysSo() {
        let examples = (0 ..< 48).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: Double(hour % 3),
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: false
            )
        }
        let expected = MigrainePredictor.insufficientData(.migraineHours)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 12, loggingStart: Date(timeIntervalSince1970: 0))

        #expect(actual == expected)
    }

    // A week of hours, but the person began logging at the last of them: the 22 hours a migraine
    // followed and that last one make 23 to fit to, too few.
    @Test func fewerThanADayOfTrainableHoursFitsNoModel() {
        let examples = (0 ..< 168).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: Double(hour % 3),
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour >= 10 && hour < 32
            )
        }
        let expected = MigrainePredictor.insufficientData(.migraineHours)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 1, loggingStart: Date(timeIntervalSince1970: 167 * 3_600))

        #expect(actual == expected)
    }

    // The person's first entry is a migraine at hour 100, logged 20 hours ago: the hours fitted end
    // a day before now, at hour 96, so the only trainable ones are the 20 the migraine followed, and
    // no hour since logging began has had a day without one after it. The wait is for a day of
    // logging, not for hours of weather.
    @Test func aFirstMigraineLoggedUnderADayAgoAsTheFirstEntryWaitsForADayOfLogging() {
        let examples = (0 ..< 96).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: Double(hour % 3),
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour >= 76
            )
        }
        let expected = MigrainePredictor.insufficientData(.loggingTooRecent)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 1, loggingStart: Date(timeIntervalSince1970: 100 * 3_600))

        #expect(actual == expected)
    }

    // A headache at hour 90 began the logging and a migraine followed at 100; the hours fitted end at
    // 100. All 24 before the migraine are trainable and every one is followed by it: a day of hours,
    // but of one label, and none a day past the start.
    @Test func aDayOfHoursAllBeforeTheMigraineSinceLoggingBeganWaitsForADayOfLogging() {
        let examples = (0 ..< 100).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: Double(hour % 3),
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour >= 76
            )
        }
        let expected = MigrainePredictor.insufficientData(.loggingTooRecent)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 1, loggingStart: Date(timeIntervalSince1970: 90 * 3_600))

        #expect(actual == expected)
    }

    // Migraines every day since logging began three days ago: no hour is without one after it, but
    // the hours reach two days past the start, so it isn't the logging that is too new.
    @Test func hoursAllBeforeMigrainesReachingADayPastTheStartStillWantHours() {
        let examples = (0 ..< 72).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: Double(hour % 3),
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: true
            )
        }
        let expected = MigrainePredictor.insufficientData(.migraineHours)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 3, loggingStart: Date(timeIntervalSince1970: 0))

        #expect(actual == expected)
    }

    // Every hour from the logging's start through exactly a day after it, each before a migraine:
    // the last is a day past the start, when an hour without one could be, so it is hours that are
    // missing, not a day of logging.
    @Test func hoursBeforeMigrainesReachingExactlyADayPastTheStartWantHours() {
        let examples = (0 ... 24).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: Double(hour % 3),
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: true
            )
        }
        let expected = MigrainePredictor.insufficientData(.migraineHours)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 1, loggingStart: Date(timeIntervalSince1970: 0))

        #expect(actual == expected)
    }

    @Test func noExamplesFitNoModel() {
        let examples: [TrainingExample] = []
        let expected = MigrainePredictor.insufficientData(.migraineHours)

        let actual = MigrainePredictor(examples: examples, migrainesLogged: 5, loggingStart: Date(timeIntervalSince1970: 0))

        #expect(actual == expected)
    }

    // An hour before the person began logging is no negative: unlabelled, it is left out, while the
    // hours a logged entry followed stay, and every hour from the start on, the start's own included.
    @Test func aMigraineFreeHourBeforeTheLoggingsStartIsNeverATrainingExample() {
        let examples = (0 ..< 6).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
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
                label: hour == 1 || hour == 2
            )
        }
        let expectedHours = [1, 2, 3, 4, 5]

        let actual = MigrainePredictor.trainable(examples, loggingStart: Date(timeIntervalSince1970: 3 * 3_600))

        #expect(actual.map { Int($0.hour.timeIntervalSince1970 / 3_600) } == expectedHours)
    }

    // The fit sees only the trainable examples: hours before the start that would teach it a fall is
    // harmless change nothing.
    @Test func theHoursBeforeTheLoggingsStartChangeNothingOfTheModel() throws {
        func example(_ hour: Int, change: Double, label: Bool) -> TrainingExample {
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: change,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: label
            )
        }
        let logged = (200 ..< 400).map { example($0, change: -Double($0 % 6), label: $0 % 6 == 5) }
        let before = (0 ..< 200).map { example($0, change: -5, label: false) }
        let start = Date(timeIntervalSince1970: 200 * 3_600)
        let expected = MigrainePredictor(examples: logged, migrainesLogged: 30, loggingStart: start)

        let actual = MigrainePredictor(examples: before + logged, migrainesLogged: 30, loggingStart: start)

        #expect(actual == expected)
        #expect(actual != MigrainePredictor(examples: before + logged, migrainesLogged: 30, loggingStart: Date(timeIntervalSince1970: 0)))
    }

    // Against a naive reference: a loop keeping each example labelled true or from the start on.
    @Test("The trainable examples are the reference's", .tags(.randomized))
    func theTrainableExamplesAreTheReferences() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let examples = (0 ..< generator.integer(in: 0 ... 50)).map { (hour: Int) -> TrainingExample in
                TrainingExample(
                    hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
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
                    label: generator.bernoulli(0.3)
                )
            }
            let start = Date(timeIntervalSince1970: Double(generator.integer(in: -3_600 ... 60 * 3_600)))
            var expected: [TrainingExample] = []
            for example in examples where example.label || example.hour >= start {
                expected.append(example)
            }

            let actual = MigrainePredictor.trainable(examples, loggingStart: start)

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // A property against a naive reference: with no migraine the predictor asks for one, and from
    // one, with no examples to fit to, for the hours.
    @Test func thePredictorWantsAMigraineAndThenHoursWithNothingToFitTo() {
        let examples: [TrainingExample] = []
        let expected = (0 ... 40).map { count in
            count < 1 ? MigrainePredictor.insufficientData(.migraines(remaining: 1)) : .insufficientData(.migraineHours)
        }

        let actual = (0 ... 40).map { MigrainePredictor(examples: examples, migrainesLogged: $0, loggingStart: Date(timeIntervalSince1970: 0)) }

        #expect(actual == expected)
    }

    @Test func aStoredPredictorDecodesToTheSamePredictor() throws {
        let examples = (0 ..< 96).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: -Double(hour % 6),
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil
                ),
                label: hour % 6 == 5
            )
        }
        let expected = [
            MigrainePredictor.insufficientData(.migraines(remaining: 1)),
            .insufficientData(.migraineHours),
            .insufficientData(.loggingTooRecent),
            .bayesianLogisticRegression(try BayesianLogisticRegression(fitting: examples))
        ]

        let actual = try JSONDecoder().decode([MigrainePredictor].self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    // The model an earlier version kept, under a case this one doesn't have, doesn't decode as this
    // one's: the risk service reads it without its predictor and fits again.
    @Test func aPredictorOfTheEarlierModelThrowsATypeMismatch() throws {
        let stored = Data(#"{"logisticRegression":{"_0":{"bias":0}}}"#.utf8)

        #expect {
            try JSONDecoder().decode(MigrainePredictor.self, from: stored)
        } throws: { error in
            guard case DecodingError.typeMismatch(let type, _) = error else { return false }
            return type == MigrainePredictor.self
        }
    }

    @Test func anAssessmentsLevelIsItsRisksOrNone() {
        let risk = MigraineRisk(probability: 0.6, median: 0.6, interval: 0.6 ... 0.6, usualProbability: 0.4, migrainesLogged: 5)
        let expected: [RiskLevel?] = [.moderate, nil, nil, nil, nil]

        let actual = [
            RiskAssessment.risk(risk),
            .insufficientData(.migraines(remaining: 2)),
            .insufficientData(.migraineHours),
            .noRecentWeather,
            .unavailable
        ].map(\.level)

        #expect(actual == expected)
    }
}
