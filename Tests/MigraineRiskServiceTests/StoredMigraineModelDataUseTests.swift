import Foundation
import MigrainePrediction
import Testing
@testable import MigraineRiskService

// The switches a model was fitted under, kept with it: a file an earlier version wrote names none,
// and was fitted with everything the person shared then.
@Suite(.timeLimit(.minutes(1)))
struct StoredMigraineModelDataUseTests {
    @Test func aModelKeptWithoutItsSwitchesReadsAsFittedWithEveryOneOn() throws {
        let alert = HighRiskAlert(lastLevel: .moderate, lastSent: nil)
        let current = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 1)),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 0,
            alert: alert,
            dataUse: DataUse(calendar: false, health: false, medications: false)
        )
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        stored["dataUse"] = nil
        let expected = DataUse.allOn

        let actual = try JSONDecoder().decode(StoredMigraineModel.self, from: JSONSerialization.data(withJSONObject: stored)).dataUse

        #expect(actual == expected)
    }

    @Test(arguments: [
        DataUse(calendar: false, health: true, medications: true),
        DataUse(calendar: true, health: false, medications: true),
        DataUse(calendar: true, health: true, medications: false),
        DataUse(calendar: false, health: false, medications: false)
    ])
    func theSwitchesAModelWasFittedUnderAreKeptWithIt(dataUse: DataUse) throws {
        let expected = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 1)),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 0,
            alert: HighRiskAlert(lastLevel: .low, lastSent: nil),
            dataUse: dataUse
        )

        let actual = try JSONDecoder().decode(StoredMigraineModel.self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
        #expect(actual.dataUse == dataUse)
    }

    // A new alert record changes the record alone: the model is still the one fitted under its switches.
    @Test func aNewAlertRecordKeepsTheSwitches() {
        let dataUse = DataUse(calendar: true, health: false, medications: true)
        let model = StoredMigraineModel(
            predictor: nil,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 2,
            alert: HighRiskAlert(lastLevel: .low, lastSent: nil),
            dataUse: dataUse
        )
        let expected = dataUse

        let actual = model.with(HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSince1970: 1_797_379_200))).dataUse

        #expect(actual == expected)
    }

    @Test func theModelMadeWithoutSwitchesIsFittedWithEveryOneOn() {
        let expected = DataUse.allOn

        let actual = StoredMigraineModel(
            predictor: nil,
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 2,
            alert: HighRiskAlert(lastLevel: .low, lastSent: nil)
        ).dataUse

        #expect(actual == expected)
    }
}
