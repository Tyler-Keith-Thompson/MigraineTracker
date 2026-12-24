import Afluent
import Events
import Foundation
import Mockable
import Synchronization
import Testing
@testable import UsageAnalytics

// The adapter over a mocked destination: it hands each batch over and waits for it to be taken.
// Stopping a batch the person opted out of while it is out is HTTPDestination's (PostHogConsentTests).
@Suite(.timeLimit(.minutes(1)))
struct AnalyticsDestinationAdapterTests {
    @Test func aBatchIsHandedToTheDestinationOnce() async throws {
        let taken = Mutex<[[UUID]]>([])
        let destination = MockAnalyticsDestination()
        given(destination).receive(.any).willProduce { batch in
            DeferredTask { taken.withLock { $0.append(batch.map(\.id)) } }
        }
        let sut = AnalyticsDestinationAdapter(destination: destination)
        let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]
        let expected = [batch.map(\.id)]

        await sut.receive(batch)

        let actual = taken.withLock { $0 }
        #expect(actual == expected)
    }

    @Test func theReceiveEndsOnlyOnceTheDestinationHasTakenTheBatch() async throws {
        let sending = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let received = Mutex(false)
        let destination = MockAnalyticsDestination()
        given(destination).receive(.any).willProduce { _ in
            DeferredTask {
                try? sending.send()
                try await release.execute()
            }
        }
        let sut = AnalyticsDestinationAdapter(destination: destination)
        let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]

        let receiving = Task {
            await sut.receive(batch)
            received.withLock { $0 = true }
        }
        try await sending.execute()
        let receivedWhileSending = received.withLock { $0 }
        try release.send()
        await receiving.value

        #expect(receivedWhileSending == false)
        #expect(received.withLock { $0 })
    }

    @Test func aDestinationThatFailsEndsTheReceive() async {
        struct Failure: Error {}
        let destination = MockAnalyticsDestination()
        given(destination).receive(.any).willProduce { _ in
            DeferredTask { throw Failure() }
        }
        let sut = AnalyticsDestinationAdapter(destination: destination)
        let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]

        await sut.receive(batch)

        verify(destination).receive(.any).called(.once)
    }
}
