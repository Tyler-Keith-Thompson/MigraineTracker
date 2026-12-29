# Sources/Telemetry

- How long the app's own work takes and how often it fails, through swift-distributed-tracing and swift-metrics' APIs alone, which reach whatever backend the app bootstrapped, or the one a test binds (withTracer, withMetricsFactory), and nothing without one: StageTiming (begin(_:) and end(_:), or measure(_:_:), which runs its work under the stage's span, so a stage measured inside it is its child, and sets the outcome: success, failure with the error's case and an error status, or cancelled for a CancellationError or anything a cancelled task throws), each stage a span named for it, a signpost, an info line and a stage.duration timer;
- countFailure(of:_:), a stage.failures counter by stage and ErrorCase.name(of:) (an enum's type and case, its payload left out; a type that describes itself, or anything else, its type alone);
- TelemetryAttribute, the one list of keys a span or a metric may carry (stage, outcome, error.case, app.version, os.version, device.family), StageOutcome and StageMetric.
- Spans wrap the risk's stages, Insights' reads and analysis, WeatherFill and its weather and air requests, a DeviceSync pass (a pass ending notSyncing counts its SyncProblem), a key-sharing pass and History's two forecast reads;
- never a value of the person's
