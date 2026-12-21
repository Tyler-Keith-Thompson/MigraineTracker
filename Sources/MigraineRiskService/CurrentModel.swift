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

extension MigrainePredictor {
    // An earlier version asked for five migraines before a fit, and kept "4 more" with one logged;
    // read back within the hour it was kept, for the same count, it would still say so though this
    // version fits from the first. So such a predictor is never current.
    /// Whether this predictor still asks for more migraines though `count` are logged, as many as
    /// ``MigrainePredictor/migrainesNeeded`` or more, as one an earlier version kept may.
    func asksForMigraines(alreadyLogged count: Int) -> Bool {
        guard case .insufficientData(.migraines) = self else { return false }
        return count >= Self.migrainesNeeded
    }
}
