import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Hunches
import Mockable
import Testing

// The sync's calls between two devices, each a file store in a directory of its own under the
// temporary directory, removed in a `defer` however the test ends, then checked gone; both hold the
// same data key through a mocked data key store. The crypto is real. Each change is stamped with the
// time it is sealed, so of two made one after the other the second is later.
@Suite(.timeLimit(.minutes(1)))
struct HunchSyncTests {
    @Test func unsyncedRecordsGivesAtMostTheLimitAndNoneOnceMarkedSynced() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let hunches = try (0 ..< 3).map { index in
            try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 830 + Double(index))])
        }
        let expectedFirst = 2
        let expectedAll = 3
        let expectedAfter: [HunchRecord] = []
        var actualFirst = 0
        var actualAll = 0
        var actualZero: [HunchRecord]?
        var actualAfter: [HunchRecord]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(directory.appending(path: "Hunches.store"))
                for hunch in hunches {
                    try await sut.keep(hunch).execute()
                }

                actualFirst = try await sut.unsyncedRecords(limit: 2).execute().count
                actualZero = try await sut.unsyncedRecords(limit: 0).execute()
                let all = try await sut.unsyncedRecords(limit: 10).execute()
                actualAll = all.count
                try await sut.markSynced(all).execute()
                actualAfter = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actualFirst == expectedFirst)
        #expect(actualZero == [])
        #expect(actualAll == expectedAll)
        #expect(actualAfter == expectedAfter)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aRecordChangedSinceItWasReadIsntMarkedSynced() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let changed = try Hunch(id: hunch.id, conditions: [
            HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 830)
        ])
        let expected = 1
        var actual = 0
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(directory.appending(path: "Hunches.store"))
                try await sut.keep(hunch).execute()
                let sent = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.keep(changed).execute()

                try await sut.markSynced(sent).execute()

                actual = try await sut.unsyncedRecords(limit: 10).execute().count
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aRecordReceivedIsKeptAsHeldByTheOthers() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let hunch = try Hunch(conditions: [HunchCondition(series: .temperature, measure: .sixHourChange, direction: .atOrBelow, threshold: 5)])
        let expectedHunches = [hunch]
        let expectedUnsynced: [HunchRecord] = []
        var actualHunches: [Hunch]?
        var actualUnsynced: [HunchRecord]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            var sent: [HunchRecord] = []
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let phone = Container.hunchFileStore(directory.appending(path: "Phone/Hunches.store"))
                try await phone.keep(hunch).execute()
                sent = try await phone.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(directory.appending(path: "Pad/Hunches.store"))
                try await sut.receive(sent).execute()

                actualHunches = try await sut.hunches().execute()
                actualUnsynced = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actualHunches == expectedHunches)
        #expect(actualUnsynced == expectedUnsynced)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func ofTwoVersionsTheOneChangedLastIsKeptOnBothDevices() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let earlier = try Hunch(id: hunch.id, conditions: [
            HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 831)
        ])
        let later = try Hunch(id: hunch.id, conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 829)])
        let expected = [later]
        let expectedPadResends = 0
        let expectedPhoneResends = 1
        var actualPhone: [Hunch]?
        var actualPad: [Hunch]?
        var actualPadResends = -1
        var actualPhoneResends = -1
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let phone = Container.hunchFileStore(directory.appending(path: "Phone/Hunches.store"))
                let pad = Container.hunchFileStore(directory.appending(path: "Pad/Hunches.store"))
                try await phone.keep(hunch).execute()
                let first = try await phone.unsyncedRecords(limit: 10).execute()
                try await phone.markSynced(first).execute()
                try await pad.receive(first).execute()
                try await pad.keep(earlier).execute()
                try await phone.keep(later).execute()
                let fromPad = try await pad.unsyncedRecords(limit: 10).execute()
                let fromPhone = try await phone.unsyncedRecords(limit: 10).execute()

                try await phone.receive(fromPad).execute()
                try await pad.receive(fromPhone).execute()

                actualPhone = try await phone.hunches().execute()
                actualPad = try await pad.hunches().execute()
                actualPadResends = try await pad.unsyncedRecords(limit: 10).execute().count
                actualPhoneResends = try await phone.unsyncedRecords(limit: 10).execute().count
            }
        }

        #expect(actualPhone == expected)
        #expect(actualPad == expected)
        #expect(actualPadResends == expectedPadResends)
        #expect(actualPhoneResends == expectedPhoneResends)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aRemovalStaysRemovedOverALaterChangeFromAnotherDevice() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let changed = try Hunch(id: hunch.id, conditions: [
            HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 829)
        ])
        let expected: [Hunch] = []
        var actualPhone: [Hunch]?
        var actualPad: [Hunch]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let phone = Container.hunchFileStore(directory.appending(path: "Phone/Hunches.store"))
                let pad = Container.hunchFileStore(directory.appending(path: "Pad/Hunches.store"))
                try await phone.keep(hunch).execute()
                try await pad.receive(try await phone.unsyncedRecords(limit: 10).execute()).execute()
                try await phone.remove(hunch.id).execute()
                try await pad.keep(changed).execute()
                let fromPad = try await pad.unsyncedRecords(limit: 10).execute()
                let fromPhone = try await phone.unsyncedRecords(limit: 10).execute()

                try await phone.receive(fromPad).execute()
                try await pad.receive(fromPhone).execute()

                actualPhone = try await phone.hunches().execute()
                actualPad = try await pad.hunches().execute()
            }
        }

        #expect(actualPhone == expected)
        #expect(actualPad == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aRecordThatDoesntOpenIsPassedOverAndTheRestAreKept() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let damaged = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let whole = try Hunch(conditions: [HunchCondition(series: .usAirQualityIndex, measure: .level, direction: .atOrAbove, threshold: 101)])
        let expected = [whole]
        var actual: [Hunch]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let phone = Container.hunchFileStore(directory.appending(path: "Phone/Hunches.store"))
                try await phone.keep(damaged).execute()
                try await phone.keep(whole).execute()
                let records = try await phone.unsyncedRecords(limit: 10).execute()
                var tampered = records[0].sealed
                tampered[tampered.count - 1] ^= 1
                let sent = [HunchRecord(name: records[0].name, keyIdentifier: records[0].keyIdentifier, sealed: tampered), records[1]]
                let sut = Container.hunchFileStore(directory.appending(path: "Pad/Hunches.store"))

                try await sut.receive(sent).execute()

                actual = try await sut.hunches().execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aRecordUnderAKeyNotHeldThrowsWrongDataKeyAndKeepsNone() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let other = DataKey()
        let key = DataKey()
        let senderKeys = MockDataKeyStore()
        given(senderKeys).dataKey().willReturn(other)
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(key)
            .dataKey(identifiedBy: .value(other.identifier)).willThrow(DataKeyError.missing)
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expectedError = HunchStoreError.wrongDataKey
        var actualError: (any Error)?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            var sent: [HunchRecord] = []
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { senderKeys }
                let phone = Container.hunchFileStore(directory.appending(path: "Phone/Hunches.store"))
                try await phone.keep(hunch).execute()
                sent = try await phone.unsyncedRecords(limit: 10).execute()
            }

            await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(directory.appending(path: "Pad/Hunches.store"))
                do {
                    try await sut.receive(sent).execute()
                } catch {
                    actualError = error
                }
            }
        }

        #expect(actualError as? HunchStoreError == expectedError)
        #expect(!FileManager.default.fileExists(atPath: directory.path.appending("/Pad/Hunches.store")))
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func markAllUnsyncedSendsEveryRecordAgainTombstonesToo() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let kept = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let removed = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 830)])
        let expected = 2
        var actual = 0
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(directory.appending(path: "Hunches.store"))
                try await sut.keep(kept).execute()
                try await sut.keep(removed).execute()
                try await sut.remove(removed.id).execute()
                try await sut.markSynced(try await sut.unsyncedRecords(limit: 10).execute()).execute()

                try await sut.markAllUnsynced().execute()

                actual = try await sut.unsyncedRecords(limit: 10).execute().count
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
