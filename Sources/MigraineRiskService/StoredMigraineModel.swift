import Foundation
import MigrainePrediction

/// What the risk service keeps between launches: the predictor it fitted, what it was fitted to and
/// with which of the person's data, and the record of the last risk and alert.
public struct StoredMigraineModel: Hashable, Sendable, Codable {
    /// The predictor fitted to the history, or `nil` when the one kept was fitted to other features
    /// than this version's or is of a kind this version doesn't have, which no risk may be worked
    /// out with.
    public let predictor: MigrainePredictor?
    /// The end of the hours the predictor was fitted to, not included.
    public let trainedThrough: Date
    /// How many migraines were logged when it was fitted.
    public let migrainesLogged: Int
    /// The last risk worked out, and when the last alert went out.
    public let alert: HighRiskAlert
    // Internal: only the service compares it, to fit again a model fitted under other switches.
    /// Which of the person's data the switches let the predictor be fitted with.
    let dataUse: DataUse

    /// A stored model of `predictor`, fitted to the hours before `trainedThrough` with
    /// `migrainesLogged` migraines logged, and the alert record `alert`.
    ///
    /// - Parameters:
    ///   - predictor: The predictor fitted to the history, or `nil` when there is none to use.
    ///   - trainedThrough: The end of the hours it was fitted to, not included.
    ///   - migrainesLogged: How many migraines were logged when it was fitted.
    ///   - alert: The last risk worked out, and when the last alert went out.
    public init(predictor: MigrainePredictor?, trainedThrough: Date, migrainesLogged: Int, alert: HighRiskAlert) {
        self.init(predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: migrainesLogged, alert: alert, dataUse: .allOn)
    }

    /// A stored model of `predictor`, as ``init(predictor:trainedThrough:migrainesLogged:alert:)``
    /// makes, fitted under the switches `dataUse`.
    init(predictor: MigrainePredictor?, trainedThrough: Date, migrainesLogged: Int, alert: HighRiskAlert, dataUse: DataUse) {
        self.predictor = predictor
        self.trainedThrough = trainedThrough
        self.migrainesLogged = migrainesLogged
        self.alert = alert
        self.dataUse = dataUse
    }

    private enum CodingKeys: String, CodingKey {
        case predictor
        case trainedThrough
        case migrainesLogged
        case alert
        case dataUse
    }

    // A model fitted to another version's features, or a predictor of a kind this version doesn't
    // have (the general rule an earlier version kept until five migraines were logged), reads
    // without its predictor rather than not at all, so the service fits it again and keeps the
    // alert record: losing that record could send a second alert the day an update changes them.
    // A predictor of no case this version has is the type mismatch the synthesized decoding throws
    // for a key it doesn't know; one of this version's cases that is damaged still fails.
    /// The stored model `decoder` holds, fitted with every switch on when it records none, and without
    /// its predictor when that was fitted to other features
    /// (``/MigrainePrediction/BayesianLogisticRegression/FeatureCountMismatch``) or is of a kind this version
    /// doesn't have.
    ///
    /// - Throws: What `decoder` and the model's parts throw, but not a predictor's
    ///   ``/MigrainePrediction/BayesianLogisticRegression/FeatureCountMismatch`` or a predictor of an unknown
    ///   kind.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            predictor = try container.decodeIfPresent(MigrainePredictor.self, forKey: .predictor)
        } catch is BayesianLogisticRegression.FeatureCountMismatch {
            predictor = nil
        } catch DecodingError.typeMismatch(let type, _) where type == MigrainePredictor.self {
            predictor = nil
        }
        trainedThrough = try container.decode(Date.self, forKey: .trainedThrough)
        migrainesLogged = try container.decode(Int.self, forKey: .migrainesLogged)
        alert = try container.decode(HighRiskAlert.self, forKey: .alert)
        // A model kept before the switches existed was fitted with everything the person shared.
        dataUse = try container.decodeIfPresent(DataUse.self, forKey: .dataUse) ?? .allOn
    }

    /// The same model, with `alert` as its alert record.
    func with(_ alert: HighRiskAlert) -> StoredMigraineModel {
        StoredMigraineModel(predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: migrainesLogged, alert: alert, dataUse: dataUse)
    }
}
