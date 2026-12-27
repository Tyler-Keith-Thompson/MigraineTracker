import Afluent
import DependencyInjection
import IntentSupport
import Synchronization
import Testing

// `.useProduction()` resolves the app's own factory, whose one gate the app opens and every intent waits at.
@Suite(.timeLimit(.minutes(1)))
struct IntentGateTests {
    @Test func whatWaitsGoesThroughOnceTheGateOpensAndSoDoesWhatComesAfter() async throws {
        try await withTestContainer {
            Container.intentGate.useProduction()
            let sut = Container.intentGate()

            let waiting = Task { try await sut.waitUntilOpen() }
            Container.intentGate().open()

            try await waiting.value
            try await sut.waitUntilOpen()
        }
    }

    // On one serial executor, so each yield hands the turn to the wait: one that could pass has passed by
    // the time they end. A closed gate never lets it through, however many turns it gets.
    @Test func nothingGoesThroughBeforeTheGateOpens() async throws {
        let executor: QueueExecutor = .queue(label: "nothingGoesThroughBeforeTheGateOpens")
        try await withTaskExecutorPreference(executor) {
            try await withTestContainer {
                Container.intentGate.useProduction()
                let sut = Container.intentGate()
                let hasPassed = Mutex(false)

                try await withThrowingTaskGroup(of: Void.self) { group in
                    group.addTask(executorPreference: executor) {
                        try await sut.waitUntilOpen()
                        hasPassed.withLock { $0 = true }
                    }
                    for _ in 0 ..< 1000 {
                        await Task.yield()
                    }
                    let passedWhileClosed = hasPassed.withLock { $0 }
                    sut.open()
                    try await group.waitForAll()

                    #expect(!passedWhileClosed)
                    #expect(hasPassed.withLock { $0 })
                }
            }
        }
    }

    @Test func aWaitCancelledAtAClosedGateThrows() async {
        await withTestContainer {
            Container.intentGate.useProduction()
            let sut = Container.intentGate()

            let waiting = Task { try await sut.waitUntilOpen() }
            waiting.cancel()

            await #expect(throws: CancellationError.self) { try await waiting.value }
        }
    }
}
