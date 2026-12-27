import Testing

/// The suites whose tests need the machine to themselves, run one at a time: one holds a fit to a
/// number of seconds, and another fits on every core at once.
@Suite("MigrainePrediction: optimized", .serialized)
enum OptimizedPredictionTests {}
