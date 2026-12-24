import Afluent
import Clocks
import DependencyInjection
import Foundation
import os
import SharingRecord
import UsageAnalytics

// The person's consent has no stream of changes, so it is asked every 10 seconds, as RemoteLogging
// asks it: recording starts once they share and stops, dropping what it held, once they don't. Every
// sixth time, once a minute, what was recorded goes, the spans and the metrics in a request each, so
// a quiet app sends twice a minute at most and nothing when nothing ran. One loop does both, so a
// send never runs beside a change of consent; a send that waits out a busy Axiom holds the next
// question until it ends, and the timer, which keeps to its schedule, asks at once then.
struct _TelemetryExporter: TelemetryExporter {
    private static let logger = Logger(subsystem: "TelemetryExport", category: "TelemetryExporter")

    /// How often the person's consent is asked.
    static let consentInterval: Duration = .seconds(10)
    /// How many questions of consent pass between sends: once a minute.
    static let questionsBetweenSends = 6

    @ConstructorInjected(Container.telemetryRecorder) private var recorder: TelemetryRecorder
    @ConstructorInjected(Container.analyticsClient) private var analytics: any AnalyticsClient
    @ConstructorInjected(Container.axiomOTLPService) private var service: any AxiomOTLPService
    @ConstructorInjected(Container.telemetryExportClock) private var clock: AnyClock<Duration>
    // Resolved as the exporter is made, so the app registers the record's file store first.
    @ConstructorInjected(Container.sharingRecordStore) private var sharingRecord: SharingRecordStore

    func run(_ configuration: TelemetryExportConfiguration) async {
        guard let otlp = try? AxiomOTLP(
            token: configuration.token,
            tracesDataset: configuration.tracesDataset,
            metricsDataset: configuration.metricsDataset
        ) else {
            return
        }
        Self.follow(analytics, recorder: recorder)
        var questions = 0
        // The timer ends once the task is cancelled.
        for await _ in TimerSequence.publish(every: Self.consentInterval, clock: clock) {
            questions += 1
            Self.follow(analytics, recorder: recorder)
            if questions.isMultiple(of: Self.questionsBetweenSends) {
                await Self.send(recorder, through: service, to: otlp, resource: configuration.resource, recordingIn: sharingRecord)
            }
        }
        recorder.stop()
    }

    /// Starts recording while the person shares, and stops it, dropping what it held, while they
    /// don't.
    private static func follow(_ analytics: any AnalyticsClient, recorder: TelemetryRecorder) {
        if analytics.isGranted {
            recorder.start(at: .nanosecondsNow)
        } else {
            recorder.stop()
        }
    }

    /// Sends what `recorder` holds, the spans and the metrics apart, keeping what fails to go for the
    /// next send and recording in `sharingRecord` each request Axiom took; nothing while it isn't
    /// recording, as the person doesn't share.
    private static func send(
        _ recorder: TelemetryRecorder,
        through service: any AxiomOTLPService,
        to otlp: AxiomOTLP,
        resource: TelemetryResource,
        recordingIn sharingRecord: any SharingRecordStore
    ) async {
        let batch = recorder.drain(at: .nanosecondsNow)
        if !batch.spans.isEmpty {
            do {
                try await service.export(OTLPEncoding.traces(batch.spans, resource: resource), signal: .traces, to: otlp).execute()
                await record(OTLPReadableJSON.traces(batch.spans, resource: resource), in: sharingRecord)
            } catch is CancellationError {
                return
            } catch {
                logger.notice("Sending \(batch.spans.count) spans failed; they're kept for the next send")
                recorder.keep(spans: batch.spans)
            }
        }
        if !batch.points.isEmpty {
            do {
                try await service.export(OTLPEncoding.metrics(batch.points, resource: resource), signal: .metrics, to: otlp).execute()
                await record(OTLPReadableJSON.metrics(batch.points, resource: resource), in: sharingRecord)
            } catch is CancellationError {
                return
            } catch {
                logger.notice("Sending \(batch.points.count) metric points failed; they're kept for the next send")
                recorder.keep(points: batch.points)
            }
        }
    }

    // One item an export, rather than one a span or a point: a minute can hold a thousand spans,
    // and the record keeps the newest 200 exports apart from the usage events and log lines
    // (SharingRecordRetention), so a month of them pushes none of those out. In a task of its own,
    // which the run's cancellation doesn't reach: Axiom took the request and the recorder let its
    // spans or points go, so nothing would record them later. A failure is logged and sends nothing
    // again. Each item's identifier is drawn at random, as a request Axiom took is never sent again.
    /// Records an export Axiom took, its values written as JSON.
    private static func record(_ json: Data, in sharingRecord: any SharingRecordStore) async {
        let item = SharedItem(destination: .axiom, kind: .performanceData, sentAt: Date(), json: json)
        await Task {
            do {
                try await sharingRecord.record([item]).execute()
            } catch {
                logger.notice("Recording what Axiom took failed: \(String(describing: error), privacy: .public)")
            }
        }.value
    }
}

extension UInt64 {
    // The system's clock, as the spans' times are: a point's span of time is a moment of the day,
    // which no clock a test moves gives.
    /// Nanoseconds since 1970 now.
    fileprivate static var nanosecondsNow: UInt64 {
        UInt64(Swift.max(0, Date().timeIntervalSince1970 * 1e9))
    }
}

extension Container {
    /// The clock the exporter asks for consent and sends on.
    package static let telemetryExportClock = Factory { AnyClock(ContinuousClock()) }
}
