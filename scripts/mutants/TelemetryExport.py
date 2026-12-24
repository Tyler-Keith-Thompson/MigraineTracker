# Planted bugs for TelemetryExport; run with `just mutate TelemetryExport`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/TelemetryExport/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# The transport-failure retry's `true` is picked with `nth=RETRY`, the occurrences of `true` before it
# counted, comments included.
#
# Not planted: the transport's URLSession settings (timeouts, TLS floor) in AxiomOTLPService.swift.
# Every test registers a mocked transport, and the on-device check is what reaches Axiom.
#
# Not planted: the exporter's own CancellationError branches in send. A cancelled send ends the run,
# whose recorder stops and drops what it held, so returning early or keeping what failed ends alike.
#
# Not planted: TelemetrySpan's addEvent, recordError and addLink, which keep nothing on purpose; a
# test adds an event and pins that only the listed attributes go.
#
# TelemetryExport.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed.

TESTS = ["TelemetryExportTests"]

W = "ProtobufWriter.swift"
V = "TelemetryAttributeValue.swift"
P = "TelemetrySpan.swift"
T = "TelemetryTracer.swift"
R = "TelemetryRecorder.swift"
F = "TelemetryMetricsFactory.swift"
E = "OTLPEncoding.swift"
A = "AxiomOTLP.swift"
S = "AxiomOTLPService.swift"
X = "_TelemetryExporter.swift"
J = "OTLPReadableJSON.swift"
D = "SentPerformanceData.swift"

RETRY = 1

MUTANTS = [
    # The wire format.
    Mutant("varintnocontinuation", W, "UInt8(truncatingIfNeeded: rest) | 0x80", "UInt8(truncatingIfNeeded: rest & 0x7F)"),
    Mutant("varintsixbits", W, "rest >>= 7", "rest >>= 6", mode="stmt"),
    Mutant("varintstopsearly", W, "rest >= 0x80", "rest > 0x80"),
    Mutant("keyunshifted", W, "number << 3 | wireType.rawValue", "number << 2 | wireType.rawValue"),
    Mutant("lengthleftout", W, "varint(UInt64(value.count))", "", mode="stmt"),
    Mutant("fixed64bigendian", W, "value >> UInt64(shift)", "value >> UInt64(56 - shift)"),
    Mutant("doubleasvarint", W, "fixed64Field(number, value.bitPattern)", "varintField(number, value.bitPattern)", mode="stmt"),
    Mutant("packednotpacked", W, "bytesField(number, packed.bytes)", "bytes += packed.bytes", mode="stmt"),
    # Only the listed keys, the last value winning, sorted.
    Mutant("everykeykept", V, "listed.contains(key)", "true"),
    Mutant("firstvaluewins", V, "byKey[key] = value", "byKey[key] = byKey[key] ?? value", mode="stmt"),
    Mutant("unsortedattributes", V, "byKey.keys.sorted()", "Array(byKey.keys)"),
    # Spans.
    Mutant("spanalwaysrecording", P, "recorder != nil && !state.withLock { $0.hasEnded }", "recorder != nil"),
    Mutant("statusalwaysok", P, "status.code == .error ? .error : .ok", "RecordedSpan.Status.ok"),
    Mutant("spanendedtwicekepttwice", P, "guard !state.hasEnded else { return nil }", "", mode="stmt"),
    Mutant("everyattributekept", P, "TelemetryAttributeValue.allowed(pairs)", "pairs.map { TelemetryAttributeValue(key: $0.0, value: $0.1) }"),
    Mutant("namechangeignored", P, "state.withLock { $0.operationName = newValue }", "", mode="stmt"),
    Mutant("childnewtrace", T, "parentIdentity?.traceID ?? .randomBytes(count: 16)", "[UInt8].randomBytes(count: 16)"),
    Mutant("shortspanid", T, ".randomBytes(count: 8)", "[UInt8].randomBytes(count: 4)"),
    Mutant("noparent", T, "parentIdentity?.spanID", "[UInt8]?.none"),
    Mutant("spanidentitynotpassedon", T, "spanContext.telemetrySpanIdentity = identity", "", mode="stmt"),
    Mutant("spanrecordswhilestopped", T, "recorder.isRecording ? recorder : nil", "Optional(recorder)"),
    # The recorder.
    Mutant("countsbeforestart", R, "guard state.isRecording else { return }", "", mode="stmt", nth=1),
    Mutant("stopkeepsspans", R, "$0 = State()", "$0.isRecording = false", mode="stmt"),
    Mutant("startresetswindow", R, "guard !state.isRecording else { return }", "", mode="stmt"),
    Mutant("spansunbounded", R, "state.spans.removeFirst(Swift.max(0, state.spans.count - Self.capacity))", "", mode="stmt"),
    Mutant("oldestspanskept", R, "state.spans.removeFirst(Swift.max(0, state.spans.count - Self.capacity))", "state.spans = Array(state.spans.prefix(Self.capacity))", mode="stmt"),
    Mutant("countoverflowwraps", R, "state.counters[key] = overflow ? .max : sum", "state.counters[key] = overflow ? 0 : sum", mode="stmt"),
    Mutant("sumoverflowwraps", R, "sum = overflow ? .max : total", "sum = overflow ? 0 : total", mode="stmt"),
    Mutant("countsnotcounted", R, "count += 1", "", mode="stmt"),
    Mutant("minismax", R, "min = Swift.min(min, nanoseconds)", "min = Swift.max(min, nanoseconds)", mode="stmt"),
    Mutant("countersnotreset", R, "state.counters = [:]", "", mode="stmt"),
    Mutant("windownotmoved", R, "state.windowStart = now", "", mode="stmt", nth=1),
    Mutant("keptpointslast", R, "state.keptPoints + (counts + durations).sorted(by: MetricPoint.isOrderedBefore)", "(counts + durations).sorted(by: MetricPoint.isOrderedBefore) + state.keptPoints"),
    Mutant("keptspanslast", R, "(spans + state.spans).suffix(Self.capacity)", "(state.spans + spans).suffix(Self.capacity)"),
    Mutant("keepwhilestopped", R, "guard state.isRecording else { return }", "", mode="stmt", nth=3),
    # Metrics.
    Mutant("everydimensionkept", F, "TelemetryAttributeValue.allowed(dimensions)", "dimensions.map { TelemetryAttributeValue(key: $0.0, value: $0.1) }", nth=0),
    Mutant("counterincrementsone", F, "recorder.increment(label, attributes: attributes, by: amount)", "recorder.increment(label, attributes: attributes, by: 1)", mode="stmt"),
    Mutant("timerdropped", F, "recorder.record(label, attributes: attributes, nanoseconds: duration)", "", mode="stmt"),
    # The OTLP bodies.
    # The resource's service name alone, an expression of its own.
    Mutant("noservicename", E, "OTLPEncoding.serviceName", "\"\""),
    Mutant("noparentfield", E, "bytesField(4, parent)", "", mode="stmt"),
    Mutant("kindunspecified", E, "varintField(6, Self.internalKind)", "varintField(6, 0)", mode="stmt"),
    Mutant("endasstart", E, "fixed64Field(8, span.end)", "fixed64Field(8, span.start)", mode="stmt"),
    Mutant("cumulative", E, "histogram.varintField(2, Self.deltaTemporality)", "histogram.varintField(2, 2)", mode="stmt"),
    Mutant("notmonotonic", E, "sum.varintField(3, 1)", "", mode="stmt"),
    Mutant("timerinnanoseconds", E, "doubleField(5, Double(sum) / OTLPEncoding.nanosecondsPerMillisecond)", "doubleField(5, Double(sum))"),
    Mutant("timerunitone", E, 'metric.isTimer ? "ms" : "1"', '"1"'),
    Mutant("histogramnocount", E, "fixed64Field(4, count)", "", mode="stmt"),
    Mutant("maxasmin", E, "Double(max)", "Double(min)"),
    Mutant("onemetricapoint", E, "$0.label == point.label && $0.isTimer == point.isTimer", "false"),
    # The endpoints and the token.
    Mutant("blanktokentaken", A, "!token.isEmpty", "true"),
    Mutant("tokenuntrimmed", A, '(token ?? "").trimmingCharacters(in: .whitespacesAndNewlines)', 'token ?? ""'),
    Mutant("anymetricsdataset", A, "metricsDataset.isDatasetName", "true"),
    Mutant("longdataset", A, "(1...128).contains(utf8.count)", "(1...129).contains(utf8.count)"),
    Mutant("tracesendpoint", A, '#URL("https://api.axiom.co/v1/traces")', '#URL("https://api.axiom.co/v1/metrics")'),
    # The service.
    Mutant("metricsunderdataset", S, 'HTTPField.Name("X-Axiom-Metrics-Dataset")!', 'HTTPField.Name("X-Axiom-Dataset")!'),
    Mutant("metricstotraces", S, "(AxiomOTLP.metricsEndpoint, Self.metricsDatasetField, otlp.metricsDataset)", "(AxiomOTLP.tracesEndpoint, Self.metricsDatasetField, otlp.metricsDataset)"),
    Mutant("nobearer", S, "request.headerFields.setValue(Authorization(try .bearer(token)))", "", mode="stmt"),
    Mutant("jsonbody", S, 'MediaType(type: "application", subtype: "x-protobuf")', 'MediaType(type: "application", subtype: "json")'),
    Mutant("busynotwaited", S, ".seconds(120)", "Duration.zero"),
    Mutant("notretried", S, "true", "false", nth=RETRY),
    # The run.
    Mutant("consentnotfollowed", X, "analytics.isGranted", "true"),
    Mutant("sendseveryquestion", X, "questions.isMultiple(of: Self.questionsBetweenSends)", "true"),
    Mutant("failedspansdropped", X, "recorder.keep(spans: batch.spans)", "", mode="stmt"),
    Mutant("failedpointsdropped", X, "recorder.keep(points: batch.points)", "", mode="stmt"),
    Mutant("emptysent", X, "!batch.spans.isEmpty", "true"),
    # The record of what was shared: each export Axiom took, as performance data, its values the
    # body's.
    Mutant("tracesnotrecorded", X, "await record(OTLPReadableJSON.traces(batch.spans, resource: resource), in: sharingRecord)", "", mode="stmt"),
    Mutant("metricsnotrecorded", X, "await record(OTLPReadableJSON.metrics(batch.points, resource: resource), in: sharingRecord)", "", mode="stmt"),
    Mutant("recordedaslogline", X, "kind: .performanceData, sentAt", "kind: .logLine, sentAt"),
    Mutant("recordedwhatfailed", X, "recorder.keep(spans: batch.spans)", "recorder.keep(spans: batch.spans)\n                await record(OTLPReadableJSON.traces(batch.spans, resource: resource), in: sharingRecord)", mode="stmt"),
    Mutant("readablenoparent", J, "parentSpanId = span.parentSpanID?.hexadecimal", "parentSpanId = nil"),
    Mutant("readableendisstart", J, "end = span.end.readableTime", "end = span.start.readableTime"),
    Mutant("readableokunset", J, "case .ok: \"ok\"", "case .ok: \"unset\""),
    Mutant("readablenoattributes", J, "attributes = span.attributes.readable", "attributes = [:]"),
    Mutant("readablenodimensions", J, "dimensions = point.attributes.readable", "dimensions = [:]"),
    Mutant("readablesuminnanoseconds", J, "self.sum = Double(sum) / OTLPEncoding.nanosecondsPerMillisecond", "self.sum = Double(sum)"),
    Mutant("readableeverythingcounter", J, "kind = metric.isTimer ? \"timer\" : \"counter\"", "kind = \"counter\""),
    Mutant("readablenanosunpadded", J, "String(repeating: \"0\", count: 9 - digits.count)", "\"\""),
    Mutant("readablehexunpadded", J, "digits.count == 1 ? \"0\" + digits : digits", "digits"),
    Mutant("readablenoresource", J, "ReadableTraces(resource: resource.readable,", "ReadableTraces(resource: [:],"),
    # What Settings shows of it: each value by its path, with its words.
    Mutant("nowords", D, "memberMeanings.first { $0.name == pattern }?.meaning ?? unexplained", "unexplained"),
    Mutant("zerobased", D, "\"\\(path)[\\(offset + 1)]\"", "\"\\(path)[\\(offset)]\""),
    Mutant("listedorderreversed", D, "case let (first?, second?): first < second", "case let (first?, second?): first > second"),
    Mutant("onepieceplural", D, "spans.count == 1", "spans.count == 0"),
]
