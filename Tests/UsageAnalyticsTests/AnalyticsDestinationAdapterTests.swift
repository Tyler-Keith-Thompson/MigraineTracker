import Afluent
import Events
import Foundation
import Mockable
import Synchronization
import Testing
import Trackers
@testable import UsageAnalytics

// The adapter over a mocked destination whose sending waits on a gate the test opens, so the
// person's choice changes while a batch is out.
@Suite(.timeLimit(.minutes(1)))
struct AnalyticsDestinationAdapterTests {
    @Test func aBatchStillBeingSentWhenThePersonOptsOutIsStopped() async throws {
        let sending = SingleValueSubject<Void>()
        let stopped = SingleValueSubject<Bool>()
        let destination = MockAnalyticsDestination()
        given(destination).receive(.any).willProduce { _ in
            DeferredTask {
                try? sending.send()
                do {
                    try await SingleValueSubject<Void>().execute()
                    try? stopped.send(false)
                } catch {
                    try? stopped.send(Task.isCancelled)
                }
            }
        }
        let consent = Consent([.analytics: .granted, .advertising: .denied, .functional: .denied, .personalization: .denied])
        let sut = AnalyticsDestinationAdapter(destination: destination, consent: consent)
        let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]

        let receiving = Task { await sut.receive(batch) }
        try await sending.execute()
        consent.deny(.analytics)
        await receiving.value

        let actual = try await stopped.execute()
        #expect(actual)
    }

    @Test func aBatchTakenWhileThePersonSharesEndsTheReceiveWithNoDecisionComing() async throws {
        let taken = Mutex<[[UUID]]>([])
        let destination = MockAnalyticsDestination()
        given(destination).receive(.any).willProduce { batch in
            DeferredTask { taken.withLock { $0.append(batch.map(\.id)) } }
        }
        let consent = Consent([.analytics: .granted, .advertising: .denied, .functional: .denied, .personalization: .denied])
        let sut = AnalyticsDestinationAdapter(destination: destination, consent: consent)
        let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]

        await sut.receive(batch)

        #expect(taken.withLock { $0 } == [batch.map(\.id)])
    }

    @Test func aBatchHandedOverOnceThePersonOptedOutIsDroppedWithoutWaitingForIt() async {
        let destination = MockAnalyticsDestination()
        given(destination).receive(.any).willProduce { _ in
            DeferredTask { try await SingleValueSubject<Void>().execute() }
        }
        let consent = Consent([.analytics: .denied, .advertising: .denied, .functional: .denied, .personalization: .denied])
        let sut = AnalyticsDestinationAdapter(destination: destination, consent: consent)
        let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]

        await sut.receive(batch)
    }
}
