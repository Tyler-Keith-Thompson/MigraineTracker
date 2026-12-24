import DependencyInjection
import Telemetry
@testable import TelemetryExport
import Testing
import Tracing

// The tracer the app bootstraps, bound to each test's task with withTracer, over the real recorder.
@Suite
struct TelemetryTracerTests {
    @Test func aSpanThatEndsWhileRecordingIsKeptWithItsListedStringAttributesAlone() throws {
        try withTestContainer {
            Container.telemetryRecorder.useProduction()
            Container.telemetryTracer.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryTracer()
            recorder.start(at: 0)

            withTracer(sut) {
                withSpan("Working out the risk") { span in
                    span.attributes["stage"] = "Working out the risk"
                    span.attributes["outcome"] = 3
                    span.attributes["latitude"] = "37.33"
                    span.attributes["error.case"] = "WeatherHistoryError.rejected"
                    span.setStatus(SpanStatus(code: .error, message: "Migraine at 3 AM"))
                    span.addEvent("Read 42 entries")
                }
            }
            let actual = recorder.drain(at: 1).spans

            let span = try #require(actual.first)
            #expect(actual.count == 1)
            #expect(span.name == "Working out the risk")
            #expect(span.attributes == [
                TelemetryAttributeValue(key: "error.case", value: "WeatherHistoryError.rejected"),
                TelemetryAttributeValue(key: "stage", value: "Working out the risk")
            ])
            #expect(span.status == .error)
            #expect(span.traceID.count == 16)
            #expect(span.spanID.count == 8)
            #expect(span.parentSpanID == nil)
            #expect(span.start <= span.end)
        }
    }

    @Test func aChildSpanJoinsItsParentsTraceUnderIt() throws {
        try withTestContainer {
            Container.telemetryRecorder.useProduction()
            Container.telemetryTracer.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryTracer()
            recorder.start(at: 0)

            withTracer(sut) {
                withSpan("Filling the weather") { _ in
                    withSpan("Requesting the weather") { _ in }
                }
                withSpan("Syncing with the other devices") { _ in }
            }
            let actual = recorder.drain(at: 1).spans

            let child = try #require(actual.first { $0.name == "Requesting the weather" })
            let parent = try #require(actual.first { $0.name == "Filling the weather" })
            let other = try #require(actual.first { $0.name == "Syncing with the other devices" })
            #expect(child.traceID == parent.traceID)
            #expect(child.parentSpanID == parent.spanID)
            #expect(child.spanID != parent.spanID)
            #expect(other.traceID != parent.traceID)
            #expect(other.parentSpanID == nil)
        }
    }

    @Test func aSpanBegunWhileNotRecordingIsNeverKeptEvenIfItEndsWhileRecording() {
        withTestContainer {
            Container.telemetryRecorder.useProduction()
            Container.telemetryTracer.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryTracer()

            let wasRecording = withTracer(sut) {
                withSpan("Sharing the data keys") { span in
                    recorder.start(at: 0)
                    return span.isRecording
                }
            }
            let actual = recorder.drain(at: 1)

            #expect(wasRecording == false)
            #expect(actual.spans.isEmpty)
        }
    }

    @Test func aSpanEndedTwiceIsKeptOnceAndStopsRecording() {
        withTestContainer {
            Container.telemetryRecorder.useProduction()
            Container.telemetryTracer.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryTracer()
            recorder.start(at: 0)

            let (wasRecording, isRecording) = withTracer(sut) {
                withSpan("Reading the forecast for History") { span in
                    let wasRecording = span.isRecording
                    span.end()
                    return (wasRecording, span.isRecording)
                }
            }
            let actual = recorder.drain(at: 1)

            #expect(wasRecording)
            #expect(isRecording == false)
            #expect(actual.spans.count == 1)
        }
    }

    @Test func aSpansNameCanChangeUntilItEnds() {
        withTestContainer {
            Container.telemetryRecorder.useProduction()
            Container.telemetryTracer.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryTracer()
            recorder.start(at: 0)

            withTracer(sut) {
                withSpan("Reading") { span in
                    span.operationName = "Reading the stored models"
                }
            }
            let actual = recorder.drain(at: 1)

            #expect(actual.spans.map(\.name) == ["Reading the stored models"])
        }
    }

    @Test func noContextIsPutOnARequestOrTakenFromOne() {
        withTestContainer {
            Container.telemetryRecorder.useProduction()
            Container.telemetryTracer.useProduction()
            let recorder = Container.telemetryRecorder()
            let sut = Container.telemetryTracer()
            recorder.start(at: 0)
            var headers: [String: String] = [:]
            var extracted = InstrumentationContext.topLevel

            withTracer(sut) {
                withSpan("Requesting the weather") { span in
                    sut.inject(span.context, into: &headers, using: DictionaryInjector())
                }
            }
            sut.extract(["traceparent": "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01"], into: &extracted, using: DictionaryExtractor())

            #expect(headers.isEmpty)
            #expect(extracted.telemetrySpanIdentity == nil)
        }
    }
}

struct DictionaryInjector: Injector {
    func inject(_ value: String, forKey key: String, into carrier: inout [String: String]) {
        carrier[key] = value
    }
}

struct DictionaryExtractor: Extractor {
    func extract(key: String, from carrier: [String: String]) -> String? {
        carrier[key]
    }
}
