import Afluent
import AfluentTesting
import Announcements
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import Synchronization
import Testing
@testable import RootFeature

@Suite(.timeLimit(.minutes(1)))
struct LostMigrainesServicesTests {
    // Off the main actor, and without the main serial executor the view tests run under, which would put
    // everything on the main thread.
    @Test func whatTryingAgainEndedInIsAnnouncedOnceOnTheMainActor() async throws {
        try await withTestContainer {
            let log = MockMigraineLogStore()
            given(log).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            Container.healthService.register { MockHealthService() }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
            Container.migraineLogClock.register { clock }
            let onMain = Mutex<[Bool]>([])
            let announcements = MockAnnouncementService()
            given(announcements).announce(.any).willProduce { _ in onMain.withLock { $0.append(Thread.isMainThread) } }
            Container.announcementService.register { announcements }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let sut = LostMigrainesServices()
            MigraineLogState.failed(entry).abandon(
                health: Container.healthService(),
                records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                lost: sut.lost,
                queue: Container.healthWriteQueue()
            )
            let lost = try #require(sut.lost.entries.first)
            let dates = LostMigraineDates(
                locale: Locale(identifier: "en_US"),
                calendar: Calendar(identifier: .gregorian),
                timeZone: try #require(TimeZone(identifier: "UTC")),
                clock: clock
            )
            let expected = "Your migraine still wasn't saved. It started Tuesday, December 15 at 3:42\u{202F}PM."

            sut.retry(lost, dates: dates)

            try await wait(until: !onMain.withLock { $0.isEmpty }, timeout: .seconds(5))
            let actual = onMain.withLock { $0 }
            #expect(actual == [true])
            verify(announcements).announce(.value(expected)).called(.once)
        }
    }
}
