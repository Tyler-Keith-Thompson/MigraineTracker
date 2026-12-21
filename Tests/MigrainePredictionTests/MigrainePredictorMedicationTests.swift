import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

// The medication doses as features of the full set: with none shared every dose feature is
// missing and the model still fits and predicts; with doses it fits them like any other Health
// feature.
@Suite
struct MigrainePredictorMedicationTests {
    @Test func withNoDoseFeatureTheFullModelStillFitsAndGivesAFiniteRisk() throws {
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
                    health: TrainingExample.HealthFeatures(steps: Double(hour % 7) * 1_000)
                ),
                label: hour % 6 == 5
            )
        }
        let now = TrainingExample.Features(
            weather: .init(level: 1_010, rateOfChange: 0, threeHourChange: -5, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil),
            barometer: nil
        )

        let sut = MigrainePredictor(examples: examples, migrainesLogged: 30, loggingStart: Date(timeIntervalSince1970: 0))

        guard case .bayesianLogisticRegression(let model) = sut else {
            Issue.record("Expected a fitted model, got \(sut)")
            return
        }
        let actual = model.risk(of: now, migrainesLogged: 30)
        #expect(model.featureSet == .pressureAndConditions)
        #expect(actual.probability.isFinite)
        #expect(actual.probability > 0 && actual.probability < 1)
    }

    @Test func dosesThatVaryAreFittedAndChangeTheRisk() throws {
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
                    health: TrainingExample.HealthFeatures(asNeededDoses: hour % 6 == 5 ? 12 : 1)
                ),
                label: hour % 6 == 5
            )
        }
        func now(asNeededDoses: Int) -> TrainingExample.Features {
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
                health: TrainingExample.HealthFeatures(asNeededDoses: asNeededDoses)
            )
        }

        let sut = MigrainePredictor(examples: examples, migrainesLogged: 30, loggingStart: Date(timeIntervalSince1970: 0))

        guard case .bayesianLogisticRegression(let model) = sut else {
            Issue.record("Expected a fitted model, got \(sut)")
            return
        }
        let many = model.risk(of: now(asNeededDoses: 12), migrainesLogged: 30).probability
        let few = model.risk(of: now(asNeededDoses: 1), migrainesLogged: 30).probability
        #expect(many > few)
    }
}
