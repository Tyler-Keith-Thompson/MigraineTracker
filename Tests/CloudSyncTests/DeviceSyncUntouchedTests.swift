import CloudSync
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import PressureHistory
import Testing

// Whether syncing stands as on a device that never synced, read from the state kept: the real sync
// over a mocked state store, its other seams mocked and never reached.
@Suite
struct DeviceSyncUntouchedTests {
    @Test func aDeviceWithNoStateKeptIsUntouched() throws {
        let state = MockSyncStateStore()
        given(state).read().willReturn(nil)
        let expected = true

        let actual = withTestContainer {
            Container.recordSync.register { MockRecordSync() }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.dataKeyStore.register { MockDataKeyStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return Container.deviceSync().isUntouched
        }

        #expect(actual == expected)
    }

    @Test func syncOnWithNoAccountTakenIsUntouched() throws {
        let encoded = try PropertyListEncoder().encode(SyncState())
        let state = MockSyncStateStore()
        given(state).read().willReturn(encoded)
        let expected = true

        let actual = withTestContainer {
            Container.recordSync.register { MockRecordSync() }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.dataKeyStore.register { MockDataKeyStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return Container.deviceSync().isUntouched
        }

        #expect(actual == expected)
    }

    @Test func anAccountTakenIsNotUntouched() throws {
        var kept = SyncState()
        kept.account = "person"
        let encoded = try PropertyListEncoder().encode(kept)
        let state = MockSyncStateStore()
        given(state).read().willReturn(encoded)
        let expected = false

        let actual = withTestContainer {
            Container.recordSync.register { MockRecordSync() }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.dataKeyStore.register { MockDataKeyStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return Container.deviceSync().isUntouched
        }

        #expect(actual == expected)
    }

    @Test func syncTurnedOffIsNotUntouched() throws {
        var kept = SyncState()
        kept.enabled = false
        let encoded = try PropertyListEncoder().encode(kept)
        let state = MockSyncStateStore()
        given(state).read().willReturn(encoded)
        let expected = false

        let actual = withTestContainer {
            Container.recordSync.register { MockRecordSync() }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.dataKeyStore.register { MockDataKeyStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return Container.deviceSync().isUntouched
        }

        #expect(actual == expected)
    }

    // Unreadable, as before the first unlock: the onboarding then tells of syncing rather than
    // passing over it for a person who may never have used it.
    @Test func stateThatCannotBeReadCountsAsUntouched() throws {
        let state = MockSyncStateStore()
        given(state).read().willThrow(SyncStateStoreError.cannotRead)
        let expected = true

        let actual = withTestContainer {
            Container.recordSync.register { MockRecordSync() }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.dataKeyStore.register { MockDataKeyStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return Container.deviceSync().isUntouched
        }

        #expect(actual == expected)
    }

    @Test func stateThatDoesNotDecodeCountsAsUntouched() throws {
        let state = MockSyncStateStore()
        given(state).read().willReturn(Data("not a property list".utf8))
        let expected = true

        let actual = withTestContainer {
            Container.recordSync.register { MockRecordSync() }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.dataKeyStore.register { MockDataKeyStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return Container.deviceSync().isUntouched
        }

        #expect(actual == expected)
    }
}
