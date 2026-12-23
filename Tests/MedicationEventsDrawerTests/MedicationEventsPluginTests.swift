import DependencyInjection
import Foundation
import HealthService
@testable import MedicationEventsDrawer
import MigraineLog
import Mockable
import Testing

// The plugin resolves the Health store as it is made, so the app's plugin reads the store the app
// resolves; here a mock the test container holds stands in for it.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct MedicationEventsPluginTests {
    @Test func aPluginReadsTheStoreTheContainerHeldWhenItWasMade() async {
        await withTestContainer {
            let store = MockHealthStore()
            given(store).medicationDoses(in: .any).willReturn([])
            Container.healthServiceStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }

            let sut = MedicationEventsPlugin()
            await sut.model.refresh().value

            verify(store).medicationDoses(in: .any).called(.once)
        }
    }

    // The drawer keeps copies of the plugin value; a read started from one shows in every one.
    @Test func everyCopyOfAPluginSharesItsModel() {
        withTestContainer {
            let store = MockHealthStore()
            Container.healthServiceStore.register { store }
            let clock = MockWallClock()
            Container.migraineLogClock.register { clock }

            let sut = MedicationEventsPlugin()
            let copy = sut

            #expect(copy.model === sut.model)
        }
    }
}
