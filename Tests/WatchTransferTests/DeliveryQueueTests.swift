import Afluent
import AfluentTesting
import Foundation
import Synchronization
import Testing
import WatchTransfer

// Which deliveries wait for the reader, and that each counts as dealt with only once the reader asks
// for the next.
@Suite(.timeLimit(.minutes(1)))
struct DeliveryQueueTests {
    @Test func everyDeliveryWaitsInOrder() async {
        let sut = DeliveryQueue(keeping: .every)
        let expected = [["first": Data()], ["second": Data()]]

        sut.deliver(["first": Data()])
        sut.deliver(["second": Data()])
        var deliveries = sut.deliveries.makeAsyncIterator()
        let actual = [await deliveries.next(), await deliveries.next()]

        #expect(actual == expected)
    }

    @Test func theNewestDeliveryWaitsAloneAndStandsForThoseBeforeIt() async throws {
        let sut = DeliveryQueue(keeping: .newest)
        let read = SingleValueSubject<[String: Data]>()

        sut.deliver(["first": Data()])
        sut.deliver(["second": Data()])
        let reading = Task {
            for await delivery in sut.deliveries {
                try? read.send(delivery)
            }
        }
        try await sut.handled().execute()
        let actual = try await read.execute()
        reading.cancel()

        #expect(actual == ["second": Data()])
    }

    @Test func withNothingDeliveredEverythingIsHandled() async throws {
        let sut = DeliveryQueue(keeping: .every)

        try await sut.handled().execute()
    }

    @Test func aDeliveryIsHandledOnlyOnceItsReaderAsksForTheNext() async throws {
        let sut = DeliveryQueue(keeping: .every)
        let given = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let handled = Mutex(false)

        sut.deliver(["first": Data()])
        let reading = Task {
            for await _ in sut.deliveries {
                try? given.send()
                try? await release.execute()
            }
        }
        try await given.execute()
        let waiting = Task {
            try await sut.handled().execute()
            handled.withLock { $0 = true }
        }
        let early = (try? await wait(until: handled.withLock { $0 }, timeout: .milliseconds(200))) != nil
        try release.send()
        try await waiting.value
        reading.cancel()

        #expect(!early)
    }

    #if canImport(Dispatch)
    // Each turn of the serial queue lets the wait take its next step. It takes a few to begin, after which
    // nothing but a delivery dealt with or the cancellation ends it.
    @Test func aWaitThatIsCancelledThrows() async {
        let executor: QueueExecutor = .queue(label: "aWaitThatIsCancelledThrows")
        let sut = DeliveryQueue(keeping: .every)
        let ended = Mutex(false)
        sut.deliver(["first": Data()])

        let waiting = Task(executorPreference: executor) {
            defer { ended.withLock { $0 = true } }
            try await sut.handled().execute(executorPreference: executor)
        }
        for _ in 0 ..< 100 {
            await Task(executorPreference: executor) {}.value
        }
        let early = ended.withLock { $0 }
        waiting.cancel()

        #expect(!early)
        await #expect(throws: CancellationError.self) {
            try await waiting.value
        }
    }
    #endif
}
