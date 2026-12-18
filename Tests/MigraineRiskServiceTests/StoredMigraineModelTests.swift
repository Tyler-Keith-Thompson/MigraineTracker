import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigrainePrediction
import Mockable
import Testing
@testable import MigraineRiskService

// A model kept before the weather's conditions joined the features holds twelve means and
// deviations and twenty-four weights. Each test writes one by encoding a model of this version and
// cutting its numbers to that length, so the rest of the file is as this version writes it.
@Suite(.timeLimit(.minutes(1)))
struct StoredMigraineModelTests {
    @Test func aModelFittedToThePressureAloneReadsWithoutItsPredictorAndKeepsItsAlertRecord() throws {
        let alert = HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSince1970: 1_797_300_000))
        let current = StoredMigraineModel(
            predictor: .logisticRegression(try JSONDecoder().decode(LogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "means": [Double](repeating: 0.25, count: 52),
                "deviations": [Double](repeating: 1.5, count: 52),
                "weights": [Double](repeating: 0.5, count: 104),
                "bias": -0.125
            ]))),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 7,
            alert: alert
        )
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        stored["predictor"] = ["logisticRegression": ["_0": [
            "means": [Double](repeating: 0.25, count: 12),
            "deviations": [Double](repeating: 1.5, count: 12),
            "weights": [Double](repeating: 0.5, count: 24),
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

    // Only another number of features reads as no predictor; a predictor of this version's
    // features that is damaged otherwise fails as it did.
    @Test func aPredictorWithADeviationOfZeroDoesNotDecode() throws {
        let current = StoredMigraineModel(
            predictor: .pressureDropRule,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 7,
            alert: HighRiskAlert()
        )
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        stored["predictor"] = ["logisticRegression": ["_0": [
            "means": [Double](repeating: 0.25, count: 52),
            "deviations": [Double](repeating: 1.5, count: 51) + [0],
            "weights": [Double](repeating: 0.5, count: 104),
            "bias": -0.125
        ]]]
        let data = try JSONSerialization.data(withJSONObject: stored)

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(StoredMigraineModel.self, from: data)
        }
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

    @Test func aFileKeptBeforeTheConditionsReadsFromTheStoreWithoutItsPredictor() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let key = DataKey()
        let alert = HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSince1970: 1_797_300_000))
        let current = StoredMigraineModel(
            predictor: .pressureDropRule,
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
            return try await Container.migraineModelFileStore(url).model().execute()
        }

        #expect(actual == expected)
    }
}
