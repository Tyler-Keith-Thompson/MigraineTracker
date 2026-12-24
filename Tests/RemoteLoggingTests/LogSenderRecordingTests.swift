import Afluent
import Foundation
import Mockable
@testable import RemoteLogging
import SharingRecord
import Synchronization
import Testing
import UsageAnalytics

// The sender over a mocked consent, ingest and sharing record, whose recording waits on a gate the
// test opens, so the send is cancelled while what Axiom took is being recorded.
@Suite(.timeLimit(.minutes(1)))
struct LogSenderRecordingTests {
    @Test func theRecordingOfEntriesAxiomTookIsntCancelledWithTheSend() async throws {
        let recordingStarted = SingleValueSubject<Void>()
        let releaseRecording = SingleValueSubject<Void>()
        let recordingCancelled = Mutex<Bool?>(nil)
        let analytics = MockAnalyticsClient()
        given(analytics).isGranted.willReturn(true)
        let ingestService = MockAxiomIngestService()
        given(ingestService).ingest(.any, into: .any).willReturn(DeferredTask {})
        let sharingRecord = MockSharingRecordStore()
        given(sharingRecord).record(.any).willProduce { _ in
            DeferredTask {
                try? recordingStarted.send()
                try? await releaseRecording.execute()
                recordingCancelled.withLock { $0 = Task.isCancelled }
            }
        }
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let entry = RemoteLogEntry(
            date: Date(), level: .error, subsystem: "CloudSync", category: "DeviceSync", message: "A pass failed", context: context
        )
        let ingest = try AxiomIngest(token: "xaat-0123", dataset: "headfront")
        let sut = LogSender(analytics: analytics, ingestService: ingestService, ingest: ingest, sharingRecord: sharingRecord)

        let sending = Task { await sut.send([entry]) }
        try await recordingStarted.execute()
        sending.cancel()
        try releaseRecording.send()
        await sending.value

        let actual = recordingCancelled.withLock { $0 }
        #expect(actual == false)
    }
}
