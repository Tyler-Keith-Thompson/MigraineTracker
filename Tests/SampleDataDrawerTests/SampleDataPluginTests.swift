import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import PressureHistory
@testable import SampleDataDrawer
import Testing

// The plugin resolves its stores as it is made, so the app makes it after registering the stores on
// disk; here the in-memory ones the test container makes stand in for them.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SampleDataPluginTests {
    @Test func aPluginSeedsTheStoresTheContainerHeldWhenItWasMade() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            let everything = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = 3

            let sut = SampleDataPlugin()
            await sut.model.seed().value
            let actual = try await Container.migraineLogStore().entries(in: everything).execute().count

            #expect(actual == expected)
        }
    }

    // The drawer keeps copies of the plugin value; a job started from one shows in every one.
    @Test func everyCopyOfAPluginSharesItsModel() {
        withTestContainer {
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = MockWallClock()
            Container.migraineLogClock.register { clock }

            let sut = SampleDataPlugin()
            let copy = sut

            #expect(copy.model === sut.model)
        }
    }
}
