import Foundation
import MigrainePrediction

/// What the risk service keeps between launches: the predictor it fitted, what it was fitted to, and
/// the record of the last risk and alert.
public struct StoredMigraineModel: Hashable, Sendable, Codable {
    /// The predictor fitted to the history.
    public let predictor: MigrainePredictor
    /// The end of the hours the predictor was fitted to, not included.
    public let trainedThrough: Date
    /// How many migraines were logged when it was fitted.
    public let migrainesLogged: Int
    /// The last risk worked out, and when the last alert went out.
    public let alert: HighRiskAlert

    /// A stored model of `predictor`, fitted to the hours before `trainedThrough` with
    /// `migrainesLogged` migraines logged, and the alert record `alert`.
    ///
    /// - Parameters:
    ///   - predictor: The predictor fitted to the history.
    ///   - trainedThrough: The end of the hours it was fitted to, not included.
    ///   - migrainesLogged: How many migraines were logged when it was fitted.
    ///   - alert: The last risk worked out, and when the last alert went out.
    public init(predictor: MigrainePredictor, trainedThrough: Date, migrainesLogged: Int, alert: HighRiskAlert) {
        self.predictor = predictor
        self.trainedThrough = trainedThrough
        self.migrainesLogged = migrainesLogged
        self.alert = alert
    }

    /// The same model, with `alert` as its alert record.
    func with(_ alert: HighRiskAlert) -> StoredMigraineModel {
        StoredMigraineModel(predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: migrainesLogged, alert: alert)
    }
}
