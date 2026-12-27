import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import Testing
@testable import MigraineRiskService

// A model kept before the feature sets names none: one kept before the weather's conditions joined
// the features holds twelve means and deviations and twenty-four weights, and one kept while the
// conditions' levels were features fifty-two and a hundred and four. Each test writes one by
// encoding a model of this version and swapping in such a predictor, so the rest of the file is as
// this version writes it.
@Suite(.timeLimit(.minutes(1)))
struct StoredMigraineModelTests {
    @Test(arguments: [12, 52])
    func aModelKeptBeforeTheFeatureSetsReadsWithoutItsPredictorAndKeepsItsAlertRecord(features: Int) throws {
        let alert = HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSince1970: 1_797_300_000))
        let current = StoredMigraineModel(
            predictor: .bayesianLogisticRegression(try JSONDecoder().decode(
                BayesianLogisticRegression.self,
                from: JSONSerialization.data(withJSONObject: [
                    "means": [Double](repeating: 0.25, count: 215),
                    "deviations": [Double](repeating: 1.5, count: 215),
                    "varies": [Bool](repeating: true, count: 430),
                    "weights": [Double](repeating: 0.5, count: 431),
                    "precision": (0 ..< 431).flatMap { row in (0 ... row).map { $0 == row ? 4.0 : 0 } },
                    "usualProbability": 0.125
                ])
            )),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 7,
            alert: alert
        )
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        stored["predictor"] = ["logisticRegression": ["_0": [
            "means": [Double](repeating: 0.25, count: features),
            "deviations": [Double](repeating: 1.5, count: features),
            "weights": [Double](repeating: 0.5, count: 2 * features),
            "bias": -0.125
        ]]]
        let expected = StoredMigraineModel(
            predictor: nil,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 7,
            alert: alert
        )

        let actual = try JSONDecoder().decode(StoredMigraineModel.self, from: JSONSerialization.data(withJSONObject: stored))

        #expect(actual == expected)
    }

    // Only other features read as no predictor; a predictor of this version's features that is
    // damaged otherwise fails as it did.
    @Test func aPredictorWithADeviationOfZeroDoesNotDecode() throws {
        let current = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 7,
            alert: HighRiskAlert()
        )
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        stored["predictor"] = ["bayesianLogisticRegression": ["_0": [
            "means": [Double](repeating: 0.25, count: 215),
            "deviations": [Double](repeating: 1.5, count: 214) + [0],
            "varies": (0 ..< 430).map { $0 % 215 < 22 },
            "weights": [Double](repeating: 0.5, count: 45),
            "precision": (0 ..< 45).flatMap { row in (0 ... row).map { $0 == row ? 4.0 : 0 } },
            "usualProbability": 0.125
        ]]]
        let data = try JSONSerialization.data(withJSONObject: stored)

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(StoredMigraineModel.self, from: data)
        }
    }

    // The model the version before kept, fitted by gradient descent to the pressure's twelve
    // features, reads without its predictor, so the service fits the Bayesian one and the alert
    // record carries over.
    @Test func aModelKeptByGradientDescentReadsWithoutItsPredictorAndKeepsItsAlertRecord() throws {
        let alert = HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSince1970: 1_797_300_000))
        let current = StoredMigraineModel(
            predictor: .insufficientData(.migraineHours),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 6,
            alert: alert
        )
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        stored["predictor"] = ["logisticRegression": ["_0": [
            "means": [Double](repeating: 0.25, count: 12),
            "deviations": [Double](repeating: 1.5, count: 12),
            "varies": [Bool](repeating: true, count: 24),
            "weights": [Double](repeating: 0.5, count: 24),
            "bias": -0.125
        ]]]
        let expected = StoredMigraineModel(
            predictor: nil,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 6,
            alert: alert
        )

        let actual = try JSONDecoder().decode(StoredMigraineModel.self, from: JSONSerialization.data(withJSONObject: stored))

        #expect(actual == expected)
    }

    // An earlier version kept the general rule that stood in until five migraines were logged; it
    // reads without its predictor, so the service fits one and the alert record carries over.
    @Test func aModelKeptWithTheGeneralRuleReadsWithoutItsPredictorAndKeepsItsAlertRecord() throws {
        let alert = HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSince1970: 1_797_300_000))
        let current = StoredMigraineModel(
            predictor: .insufficientData(.migraineHours),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 3,
            alert: alert
        )
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        stored["predictor"] = ["pressureDropRule": [String: Any]()]
        let expected = StoredMigraineModel(
            predictor: nil,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 3,
            alert: alert
        )

        let actual = try JSONDecoder().decode(StoredMigraineModel.self, from: JSONSerialization.data(withJSONObject: stored))

        #expect(actual == expected)
    }

    @Test(arguments: [MigrainePredictor.insufficientData(.migraines(remaining: 2)), .insufficientData(.migraineHours)])
    func aModelThatWaitsForDataReadsBackTheSame(predictor: MigrainePredictor) throws {
        let expected = StoredMigraineModel(
            predictor: predictor,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 3,
            alert: HighRiskAlert(lastLevel: .low, lastSent: nil)
        )

        let actual = try JSONDecoder().decode(StoredMigraineModel.self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    @Test func aModelWithNoPredictorReadsBackTheSame() throws {
        let expected = StoredMigraineModel(
            predictor: nil,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 2,
            alert: HighRiskAlert(lastLevel: .low, lastSent: nil)
        )

        let actual = try JSONDecoder().decode(StoredMigraineModel.self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    // A model an earlier version kept, of the pressure alone (12 numbers, then 22, below 30 entries)
    // or of all it read (188), reads without its predictor, to be fitted again, and keeps the rest.
    @Test(arguments: [(12, "pressure"), (22, "pressure"), (188, "pressureAndConditions")])
    func aModelOfAnotherWidthReadsWithoutItsPredictorAndKeepsItsAlertRecord(width: Int, featureSet: String) throws {
        let alert = HighRiskAlert(lastLevel: .moderate, lastSent: Date(timeIntervalSince1970: 1_797_300_000))
        let current = StoredMigraineModel(
            predictor: nil,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 2,
            alert: alert
        )
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        stored["predictor"] = ["bayesianLogisticRegression": ["_0": [
            "featureSet": featureSet,
            "means": [Double](repeating: 0, count: width),
            "deviations": [Double](repeating: 1, count: width),
            "varies": [Bool](repeating: true, count: 2 * width),
            "weights": [Double](repeating: 0.1, count: 2 * width + 1),
            "precision": (0 ..< 2 * width + 1).flatMap { row in (0 ... row).map { $0 == row ? 100.0 : 0 } },
            "usualProbability": 0.1
        ] as [String: Any]]]
        let expected = current

        let actual = try JSONDecoder().decode(StoredMigraineModel.self, from: JSONSerialization.data(withJSONObject: stored))

        #expect(actual == expected)
    }

    @Test func aFileKeptBeforeTheConditionsReadsFromTheStoreWithoutItsPredictor() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let key = DataKey()
        let alert = HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSince1970: 1_797_300_000))
        let current = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 6,
            alert: alert
        )
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        stored["predictor"] = ["logisticRegression": ["_0": [
            "means": [Double](repeating: 0.25, count: 12),
            "deviations": [Double](repeating: 1.5, count: 12),
            "weights": [Double](repeating: 0.5, count: 24),
            "bias": -0.125
        ]]]
        let sealed = try key.seal(JSONSerialization.data(withJSONObject: stored), authenticating: Data("MigraineRiskService stored model".utf8))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try (key.identifier + sealed).write(to: url)
        let expected = StoredMigraineModel(
            predictor: nil,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 6,
            alert: alert
        )

        let actual = try await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willReturn(key)
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            return try await Container.migraineModelFileStore(url).models().execute()[PainKind.migraine.category]
        }

        #expect(actual == expected)
    }

    // MT-56: a store an earlier version kept holds one model, the migraine's, as the whole file. It
    // reads as the migraine's, alert record and all, so an update doesn't notify a second time the
    // day it is installed.
    @Test func aFileOfOneModelKeptBeforeTheKindsReadsAsTheMigrainesKeepingItsAlertRecord() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let key = DataKey()
        let model = StoredMigraineModel(
            predictor: .insufficientData(.migraineHours),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 6,
            alert: HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSince1970: 1_797_300_000))
        )
        let sealed = try key.seal(JSONEncoder().encode(model), authenticating: Data("MigraineRiskService stored model".utf8))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try (key.identifier + sealed).write(to: url)
        let expected = [PainKind.migraine.category: model]

        let actual = try await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willReturn(key)
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            return try await Container.migraineModelFileStore(url).models().execute()
        }

        #expect(actual == expected)
    }

    // Each kind is written as its kind and its model, in the kinds' order, so a reader of the opened
    // file sees which model is whose.
    @Test func eachKindIsWrittenAsItsKindAndItsModel() throws {
        let model = StoredMigraineModel(
            predictor: nil,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 2,
            alert: HighRiskAlert()
        )
        let file = StoredMigraineModels([PainKind.backPain.category: model, PainKind.jointPain(.knees).category: model])
        let expected: [[String: String]] = [["kind": "jointPain"], ["kind": "backPain"]]

        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(file)) as? [String: Any])
        let actual = (json["models"] as? [[String: Any]])?.map { $0["kind"] as? [String: String] }

        #expect(actual == expected)
    }

    @Test func aFileOfNoModelsReadsAsNone() throws {
        let data = Data(#"{"models": []}"#.utf8)

        let actual = try JSONDecoder().decode(StoredMigraineModels.self, from: data).models

        #expect(actual.isEmpty)
    }

    // A kind a later version knows and this one doesn't fails the whole file, as a damaged one does,
    // rather than drop that kind's alert record unseen.
    @Test func aFileWithAKindThisVersionDoesNotKnowDoesNotDecode() throws {
        let model = StoredMigraineModel(
            predictor: nil,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 2,
            alert: HighRiskAlert()
        )
        let file = StoredMigraineModels([PainKind.migraine.category: model])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(file)) as? [String: Any])
        var pairs = try #require(json["models"] as? [[String: Any]])
        pairs[0]["kind"] = ["kind": "neckPain"]
        json["models"] = pairs
        let data = try JSONSerialization.data(withJSONObject: json)

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(StoredMigraineModels.self, from: data)
        }
    }
}
