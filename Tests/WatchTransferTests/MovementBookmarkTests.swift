import DependencyInjection
import Foundation
import Testing
import WatchTransfer

// The real bookmark over a defaults suite of the test's own (named after it and unique to the run).
@Suite
struct MovementBookmarkTests {
    @Test func theHourIsNoneUntilItIsMovedAndThenReadBackByTheNextLaunch() throws {
        let suiteName = "MovementBookmarkTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.movementBookmarkDefaults.register { defaults }
            Container.movementBookmark.useProduction()
            let expected = Date(timeIntervalSince1970: 1_797_379_200)

            let before = Container.movementBookmark().hour
            Container.movementBookmark().move(to: expected)
            let actual = Container.movementBookmark().hour

            #expect(before == nil)
            #expect(actual == expected)
        }
    }
}
