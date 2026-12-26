// The session where WatchConnectivity doesn't exist (the Mac): there is no other device, so nothing
// arrives and nothing can be sent. Where it exists, the session is WCSession's, which no test reaches.
#if !canImport(WatchConnectivity)
import Afluent
import DependencyInjection
import Foundation
import Testing
import WatchTransfer

@Suite(.timeLimit(.minutes(1)))
struct WatchSessionStandInTests {
    @Test func sendingThrowsUnsupported() async {
        await withTestContainer {
            Container.watchSession.useProduction()

            let sut = Container.watchSession()
            sut.activate()

            await #expect(throws: WatchSessionError.unsupported) {
                try await sut.transferUserInfo(["id": Data()]).execute()
            }
        }
    }

    @Test func readingTheOutstandingTransfersThrowsUnsupported() async {
        await withTestContainer {
            Container.watchSession.useProduction()

            let sut = Container.watchSession()
            sut.activate()

            await #expect(throws: WatchSessionError.unsupported) {
                try await sut.outstandingUserInfo().execute()
            }
        }
    }

    @Test func updatingTheContextThrowsUnsupported() async {
        await withTestContainer {
            Container.watchSession.useProduction()

            let sut = Container.watchSession()
            sut.activate()

            await #expect(throws: WatchSessionError.unsupported) {
                try await sut.updateApplicationContext(["pressure": Data()]).execute()
            }
        }
    }

    @Test func noContextArrives() async {
        await withTestContainer {
            Container.watchSession.useProduction()
            let expected: [[String: Data]] = []

            let sut = Container.watchSession()
            var actual: [[String: Data]] = []
            for await context in sut.receivedApplicationContext {
                actual.append(context)
            }

            #expect(actual == expected)
        }
    }

    @Test func nothingArrivesAndNothingFails() async {
        await withTestContainer {
            Container.watchSession.useProduction()
            let expected: [[String: Data]] = []

            let sut = Container.watchSession()
            var actualReceived: [[String: Data]] = []
            for await userInfo in sut.receivedUserInfo {
                actualReceived.append(userInfo)
            }
            var actualFailed: [[String: Data]] = []
            for await userInfo in sut.failedUserInfo {
                actualFailed.append(userInfo)
            }

            #expect(actualReceived == expected)
            #expect(actualFailed == expected)
        }
    }

    @Test func readingTheLastContextThrowsUnsupported() async {
        await withTestContainer {
            Container.watchSession.useProduction()

            let sut = Container.watchSession()
            sut.activate()

            await #expect(throws: WatchSessionError.unsupported) {
                _ = try await sut.sentApplicationContext().execute()
            }
        }
    }

    @Test func readingTheComplicationBudgetThrowsUnsupported() async {
        await withTestContainer {
            Container.watchSession.useProduction()

            let sut = Container.watchSession()
            sut.activate()

            await #expect(throws: WatchSessionError.unsupported) {
                _ = try await sut.remainingComplicationTransfers().execute()
            }
        }
    }

    @Test func pushingToTheWatchFaceThrowsUnsupported() async {
        await withTestContainer {
            Container.watchSession.useProduction()

            let sut = Container.watchSession()
            sut.activate()

            await #expect(throws: WatchSessionError.unsupported) {
                try await sut.transferCurrentComplicationUserInfo(["pressure": Data()]).execute()
            }
        }
    }

    @Test func sendingAMessageThrowsUnsupported() async {
        await withTestContainer {
            Container.watchSession.useProduction()

            let sut = Container.watchSession()
            sut.activate()

            await #expect(throws: WatchSessionError.unsupported) {
                _ = try await sut.sendMessage(["request": Data()]).execute()
            }
        }
    }

    @Test func nothingIsPendingAndNoMessageArrives() async throws {
        try await withTestContainer {
            Container.watchSession.useProduction()

            let sut = Container.watchSession()
            var actualPending: [Bool] = []
            for await isPending in sut.contentPending() {
                actualPending.append(isPending)
            }
            var actualMessages = 0
            for await _ in sut.receivedMessages {
                actualMessages += 1
            }
            try await sut.deliveriesHandled().execute()

            #expect(actualPending.isEmpty)
            #expect(actualMessages == 0)
        }
    }
}
#endif
