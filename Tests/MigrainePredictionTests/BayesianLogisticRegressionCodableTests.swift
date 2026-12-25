import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

@Suite
struct BayesianLogisticRegressionCodableTests {
    @Test func aStoredModelDecodesToTheSameModel() throws {
        let examples = (0 ..< 240).map { (hour: Int) -> TrainingExample in
            let change = -Double(hour % 6)
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_000 + Double(hour % 9),
                        rateOfChange: change / 2,
                        threeHourChange: change,
                        sixHourChange: change,
                        twelveHourChange: change,
                        twentyFourHourChange: change
                    ),
                    barometer: nil
                ),
                label: hour % 6 == 5
            )
        }
        let expected = try BayesianLogisticRegression(fitting: examples, featureSet: .pressure)

        let actual = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    // The widest set keeps its name, so the model reads back with its own width rather than being
    // refused as one of the pressure's.
    @Test func aStoredModelOfTheConditionsDecodesToTheSameModel() throws {
        let examples = (0 ..< 240).map { (hour: Int) -> TrainingExample in
            let change = -Double(hour % 6)
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: .init(
                    weather: .init(
                        level: 1_000 + Double(hour % 9),
                        rateOfChange: change / 2,
                        threeHourChange: change,
                        sixHourChange: change,
                        twelveHourChange: change,
                        twentyFourHourChange: change
                    ),
                    barometer: nil
                ),
                label: hour % 6 == 5
            )
        }
        let expected = try BayesianLogisticRegression(fitting: examples, featureSet: .pressureAndConditions)

        let actual = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    // Each breaks one rule and keeps the others, so each pins its own check: no feature set, one this
    // version doesn't know, too few means, deviations, indicators of variation, weights or numbers of
    // the factor, no indicators, no factor (as the earlier model kept), and models of the widths
    // before what follows the hour joined the features, 12 and 112, before the medication doses
    // did, 122, before Health's detail did, 126, with other apps' headaches among it, 185, and
    // before the watch's movement joined it, 184.
    @Test(arguments: [
        [nil, "22", "22", "44", "1", "1"],
        ["pressureAndBarometer", "22", "22", "44", "1", "1"],
        ["pressure", "21", "22", "44", "1", "1"],
        ["pressure", "22", "21", "44", "1", "1"],
        ["pressure", "22", "22", "43", "1", "1"],
        ["pressure", "22", "22", "44", "2", "1"],
        ["pressure", "22", "22", "44", "1", "3"],
        ["pressure", "22", "22", nil, "1", "1"],
        ["pressure", "22", "22", "44", "1", nil],
        ["pressure", "12", "12", "24", "1", "1"],
        ["pressureAndConditions", "112", "112", "224", "1", "1"],
        ["pressureAndConditions", "122", "122", "244", "1", "1"],
        ["pressureAndConditions", "126", "126", "252", "1", "1"],
        ["pressureAndConditions", "185", "185", "370", "1", "1"],
        ["pressureAndConditions", "184", "184", "368", "1", "1"]
    ])
    func aStoredModelOfOtherFeaturesThrowsFeatureCountMismatch(stored: [String?]) throws {
        var model: [String: Any] = ["usualProbability": 0.1]
        model["featureSet"] = stored[0]
        model["means"] = [Double](repeating: 0, count: Int(stored[1] ?? "") ?? 0)
        model["deviations"] = [Double](repeating: 1, count: Int(stored[2] ?? "") ?? 0)
        // No number varies, so the intercept alone is weighed: one weight and a factor of one.
        model["varies"] = stored[3].map { [Bool](repeating: false, count: Int($0) ?? 0) }
        model["weights"] = [Double](repeating: 0, count: Int(stored[4] ?? "") ?? 0)
        model["precision"] = stored[5].map { [Double](repeating: 1, count: Int($0) ?? 0) }
        let data = try JSONSerialization.data(withJSONObject: model)

        #expect(throws: BayesianLogisticRegression.FeatureCountMismatch()) {
            try JSONDecoder().decode(BayesianLogisticRegression.self, from: data)
        }
    }

    // JSON can't hold infinity, so these are property lists, which can. Each breaks one rule: a
    // deviation of 0, a mean, a weight or a number of the factor that isn't finite, a factor whose
    // diagonal isn't above 0, and a usual chance of 0, 1 or infinity.
    @Test(arguments: ["deviation", "mean", "weight", "precision", "diagonal", "usualZero", "usualOne", "usualInfinite"])
    func aStoredModelThatCannotWeighFeaturesDoesNotDecode(broken: String) throws {
        var model: [String: Any] = [
            "featureSet": "pressure",
            "means": [Double](repeating: 0, count: 22),
            "deviations": [Double](repeating: 1, count: 22),
            "varies": [false, false, true] + [Bool](repeating: false, count: 41),
            "weights": [0.5, -1.0],
            "precision": [2.0, 0.5, 3.0],
            "usualProbability": 0.1
        ]
        switch broken {
        case "deviation": model["deviations"] = [Double](repeating: 1, count: 21) + [0]
        case "mean": model["means"] = [Double](repeating: 0, count: 21) + [.infinity]
        case "weight": model["weights"] = [0.5, Double.nan]
        case "precision": model["precision"] = [2.0, .infinity, 3.0]
        case "diagonal": model["precision"] = [2.0, 0.5, 0.0]
        case "usualZero": model["usualProbability"] = 0.0
        case "usualOne": model["usualProbability"] = 1.0
        default: model["usualProbability"] = Double.infinity
        }
        let stored = try PropertyListSerialization.data(fromPropertyList: model, format: .binary, options: 0)

        #expect(throws: DecodingError.self) {
            try PropertyListDecoder().decode(BayesianLogisticRegression.self, from: stored)
        }
    }

    // A weight of ln 3 on the three-hour change, the one number that varies, and a factor so large
    // the posterior has next to no spread: a fall of 1 hPa scores -ln 3 and gives a quarter. The rate
    // of change, which didn't vary, counts for nothing.
    @Test func aStoredModelInAPropertyListDecodes() throws {
        let lnThree: Double = log(3)
        let model: [String: Any] = [
            "featureSet": "pressure",
            "means": [Double](repeating: 0, count: 22),
            "deviations": [Double](repeating: 1, count: 22),
            "varies": [false, false, true] + [Bool](repeating: false, count: 41),
            "weights": [lnThree, 0.0],
            "precision": [1e6, 0.0, 1e6],
            "usualProbability": 0.1
        ]
        let stored = try PropertyListSerialization.data(fromPropertyList: model, format: .binary, options: 0)
        let expected = 0.25

        let actual = try PropertyListDecoder().decode(BayesianLogisticRegression.self, from: stored).risk(
            of: TrainingExample.Features(
                weather: .init(
                    level: 1_000,
                    rateOfChange: 3,
                    threeHourChange: -1,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil
            ),
            migrainesLogged: 1
        )

        #expect(abs(actual.probability - expected) < 1e-9)
        #expect(actual.usualProbability == 0.1)
        #expect(actual.level == .moderate)
    }
}
