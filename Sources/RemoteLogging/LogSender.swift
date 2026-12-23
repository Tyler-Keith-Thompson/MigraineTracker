import Foundation
import os
import UsageAnalytics

// An actor: the batches and the consent's changes reach the same outbox from different tasks, and
// a send waits on the network, so a Mutex would hold the consent's change behind it. The actor is
// reentrant, so an outbox emptied while a batch was sent stays empty (LogOutbox.removing(sent:)).
/// The entries waiting to be sent to Axiom, and their sending.
actor LogSender {
    private static let logger = Logger(subsystem: RemoteLogDriver.ownSubsystem, category: "LogSender")

    private let analytics: any AnalyticsClient
    private let ingestService: any AxiomIngestService
    private let ingest: AxiomIngest
    private var outbox = LogOutbox()
    /// The moment sharing was last seen turned off: an entry logged before it never goes.
    private var droppedBefore = Date.distantPast

    /// A sender to `ingest` while `analytics` says the person shares.
    init(analytics: any AnalyticsClient, ingestService: any AxiomIngestService, ingest: AxiomIngest) {
        self.analytics = analytics
        self.ingestService = ingestService
        self.ingest = ingest
    }

    // The cut-off holds back what was queued before sharing went off and reaches a batch only once
    // it is back on.
    /// Drops what waits, and every entry logged before `date` that reaches a later batch.
    ///
    /// - Parameter date: When the person was seen to turn sharing off.
    func drop(loggedBefore date: Date) {
        outbox = LogOutbox()
        droppedBefore = date
    }

    /// Sends `batch` with every entry a failed send kept, while the person shares; while they
    /// don't, drops both. What fails to go is kept for the next batch.
    ///
    /// - Parameter batch: Entries queued since the last batch, oldest first.
    func send(_ batch: [RemoteLogEntry]) async {
        guard analytics.isGranted else {
            outbox = LogOutbox()
            return
        }
        let cutOff = droppedBefore
        let loggedSinceCutOff = batch.filter { $0.time >= cutOff }
        outbox = outbox.appending(loggedSinceCutOff, now: Date())
        let sending = outbox.entries
        guard !sending.isEmpty else { return }
        do {
            try await ingestService.ingest(sending, into: ingest).execute()
            outbox = outbox.removing(sent: sending)
        } catch is CancellationError {
            return
        } catch {
            Self.logger.notice("Sending \(sending.count) entries failed; they're kept for the next send")
        }
    }
}
