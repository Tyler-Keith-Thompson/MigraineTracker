import MigrainePrediction

/// The predictor the risk is worked out with, and the stored model that holds it.
struct CurrentModel {
    // Apart from the stored model, whose predictor may be missing, so the risk is never worked out
    // with none.
    /// The predictor fitted to the hours and the entries of now.
    let predictor: MigrainePredictor
    /// The model to keep, holding ``predictor``.
    let stored: StoredMigraineModel
}
