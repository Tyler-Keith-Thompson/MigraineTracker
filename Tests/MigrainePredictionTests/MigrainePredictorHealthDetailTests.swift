import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

// Health's detail in the full set: a person who refuses every kind added to the sheet since the
// first twenty has it missing throughout, and the model still fits and predicts; one who shares
// a kind has it fitted like any other feature.
@Suite
struct MigrainePredictorHealthDetailTests {
    // The features TrainingSet gives such a person (TrainingSetHealthDetailTests pins that the
    // detail is missing): the first kinds' alone.
    @Test func withEveryKindAddedSinceRefusedTheFullModelStillFitsAndGivesAFiniteRisk() throws {
        let examples = (0 ..< 240).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: TrainingExample.Features(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: -Double(hour % 6),
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    health: TrainingExample.HealthFeatures(
                        sleepHours: Double(hour % 3 + 6),
                        steps: Double(hour % 7) * 1_000,
                        nausea: hour % 6 == 5 ? 1 : nil
                    )
                ),
                label: hour % 6 == 5
            )
        }
        let now = TrainingExample.Features(
            weather: .init(level: 1_010, rateOfChange: 0, threeHourChange: -5, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil),
            barometer: nil,
            health: TrainingExample.HealthFeatures(sleepHours: 6, steps: 2_000)
        )

        let sut = MigrainePredictor(examples: examples, migrainesLogged: 40, loggingStart: Date(timeIntervalSince1970: 0))

        guard case .bayesianLogisticRegression(let model) = sut else {
            Issue.record("Expected a fitted model, got \(sut)")
            return
        }
        let actual = model.risk(of: now, migrainesLogged: 40)
        #expect(model.featureSet == .pressureAndConditions)
        #expect(actual.probability.isFinite)
        #expect(actual.probability > 0 && actual.probability < 1)
    }

    @Test func aDetailFeatureThatVariesWithTheEpisodesIsFittedAndChangesTheRisk() throws {
        let examples = (0 ..< 240).map { (hour: Int) -> TrainingExample in
            TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: TrainingExample.Features(
                    weather: .init(
                        level: 1_010,
                        rateOfChange: 0,
                        threeHourChange: nil,
                        sixHourChange: nil,
                        twelveHourChange: nil,
                        twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    health: TrainingExample.HealthFeatures(
                        symptoms: TrainingExample.HealthSymptomFeatures(digestive: hour % 6 == 5 ? 3 : nil),
                        uvIndex: Double(hour % 4)
                    )
                ),
                label: hour % 6 == 5
            )
        }
        func now(digestive: Int?) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: 1_010,
                    rateOfChange: 0,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil,
                health: TrainingExample.HealthFeatures(symptoms: TrainingExample.HealthSymptomFeatures(digestive: digestive), uvIndex: 1)
            )
        }

        let sut = MigrainePredictor(examples: examples, migrainesLogged: 30, loggingStart: Date(timeIntervalSince1970: 0))

        guard case .bayesianLogisticRegression(let model) = sut else {
            Issue.record("Expected a fitted model, got \(sut)")
            return
        }
        let with = model.risk(of: now(digestive: 3), migrainesLogged: 30).probability
        let without = model.risk(of: now(digestive: nil), migrainesLogged: 30).probability
        #expect(with > without)
    }
}
