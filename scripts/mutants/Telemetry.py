# Planted bugs for Telemetry; run with `just mutate Telemetry`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/Telemetry/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: the signposts and the info line. Instruments and the device's log read them, and the
# tests pin no log.
#
# Not planted: Duration.nanoseconds' overflow guards. A stage would have to take 292 years.
#
# Not planted: the enums' raw values (TelemetryAttribute, StageOutcome) and StageMetric's labels:
# raw values must be literals, which a schema can't switch; TelemetryAttributeTests pins each.
#
# Telemetry.pins.json beside this file names the tests that caught each mutant; `just mutate` writes
# it, and it is committed.

TESTS = ["TelemetryTests"]

S = "StageTiming.swift"
E = "ErrorCase.swift"

MUTANTS = [
    # A stage's span and timer.
    Mutant("nostageattribute", S, "span.attributes[TelemetryAttribute.stage.rawValue] = name.text", "", mode="stmt"),
    Mutant("spannotended", S, "stage.span.end()", "", mode="stmt"),
    Mutant("notimed", S, ".recordNanoseconds(took.nanoseconds)", ".recordNanoseconds(0)"),
    Mutant("tookbackwards", S, "stage.began.duration(to: clock.now)", "clock.now.duration(to: stage.began)"),
    Mutant("childrennotunder", S, "InstrumentationContext.$current.withValue(stage.span.context)", "InstrumentationContext.$current.withValue(InstrumentationContext.topLevel)"),
    # Outcomes.
    Mutant("nosuccess", S, "stage.span.attributes[TelemetryAttribute.outcome.rawValue] = StageOutcome.success.rawValue", "", mode="stmt"),
    Mutant("cancellationfails", S, "error is CancellationError || Task.isCancelled", "Task.isCancelled"),
    Mutant("cancelledtaskfails", S, "error is CancellationError || Task.isCancelled", "error is CancellationError"),
    Mutant("noerrorcase", S, "stage.span.attributes[TelemetryAttribute.errorCase.rawValue] = ErrorCase.name(of: error)", "", mode="stmt"),
    Mutant("noerrorstatus", S, "stage.span.setStatus(SpanStatus(code: .error))", "", mode="stmt"),
    Mutant("failurenotcounted", S, "countFailure(of: name, error)", "", mode="stmt"),
    Mutant("cancellationcounted", S, "!(reason is CancellationError)", "true"),
    Mutant("cancelledtaskcounted", S, "!Task.isCancelled", "true"),
    Mutant("failurewithoutcase", S, "(TelemetryAttribute.errorCase.rawValue, ErrorCase.name(of: reason))", "(TelemetryAttribute.errorCase.rawValue, \"\")"),
    # Error cases.
    Mutant("payloadshown", E, '"\\(typeName).\\(label)"', '"\\(typeName).\\(String(describing: reason))"'),
    Mutant("descriptionshown", E, "!(reason is any CustomStringConvertible)", "true"),
    Mutant("debugdescriptionshown", E, "!(reason is any CustomDebugStringConvertible)", "true"),
    Mutant("structdescribed", E, "mirror.displayStyle == .enum", "true"),
    # The second: payloadshown, before it and earlier in the file, writes the same text into its mutant.
    Mutant("typealone", E, '"\\(typeName).\\(String(describing: reason))"', "typeName", nth=1),
]
