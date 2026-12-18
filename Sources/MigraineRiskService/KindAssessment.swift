import MigrainePrediction

/// What working out one kind's risk came to: the assessment, and what to keep for the kind.
struct KindAssessment {
    /// The kind's risk, or why there is none.
    let assessment: RiskAssessment
    /// The model to keep for the kind, with its alert record, when the models are kept: none is
    /// while any kind's alert record is unknown.
    let kept: StoredMigraineModel
}
