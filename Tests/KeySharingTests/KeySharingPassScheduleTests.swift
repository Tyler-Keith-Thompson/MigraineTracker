import Afluent
import AfluentTesting
import CloudKit
import Clocks
import ConcurrencyExtras
import DependencyInjection
import EnvelopeEncryption
import Foundation
import KeySharing
import MigraineTrackerTestSupport
import Mockable
import Testing

// When a pass runs and stops: its bound on the key sharing's clock, its caller's cancellation, and
// one pass at a time. Set up as DataKeySharingTests sets up a device (the real key sharing and data
// key store over a mocked Keychain, a held creation gate, a mocked iCloud zone), with stubs whose
// work waits on a SingleValueSubject the test sends, so a pass stands where the test wants it.
@Suite(.timeLimit(.minutes(1)))
struct KeySharingPassScheduleTests {
    @Test func aPassPastItsBoundThrowsTimedOutAndLeavesTheGateHeld() async throws {
        let reached = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let database = MockKeySharingDatabase()
        given(database).accountIsAvailable().willProduce {
            DeferredTask<Bool> {
                try? reached.send()
                try await release.execute()
                return true
            }.eraseToAnyUnitOfWork()
        }
        let keychain = MockKeychain()
        given(keychain).data(account: .any).willReturn(nil)
        let gate = DataKeyCreationGate(held: true)
        let clock = TestClock()
        let expected = KeySharingError.timedOut

        let actual = await #expect(throws: KeySharingError.self) {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.keySharingClock.register { AnyClock(clock) }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                let sut = Container.dataKeySharing()
                let pass = Task { try await sut.run().execute() }
                try await reached.execute()
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
                await clock.advance(by: .seconds(15))
                _ = try await pass.value
            }
        }

        #expect(actual == expected)
        #expect(gate.isHeld)
        verify(database).records().called(.never)
    }

    @Test func aPassThatEndsJustInsideItsBoundIsNotStopped() async throws {
        let reached = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let database = MockKeySharingDatabase()
        given(database).accountIsAvailable().willProduce {
            DeferredTask<Bool> {
                try? reached.send()
                try await release.execute()
                return false
            }.eraseToAnyUnitOfWork()
        }
        let keychain = MockKeychain()
        given(keychain).data(account: .any).willReturn(nil)
        let gate = DataKeyCreationGate(held: true)
        let clock = TestClock()
        let expected = KeySharingOutcome.localOnly

        let actual = try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.register { gate }
            Container.keySharingClock.register { AnyClock(clock) }
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            let sut = Container.dataKeySharing()
            let pass = Task { try await sut.run().execute() }
            try await reached.execute()
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(15) - .milliseconds(1))
            try release.send()
            return try await pass.value
        }

        #expect(actual == expected)
        #expect(!gate.isHeld)
    }

    @Test func aRunningPassCancelledByItsCallerThrowsCancellationErrorAndLeavesTheGateHeld() async throws {
        let reached = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce {
                DeferredTask<KeyRecords?> {
                    try? reached.send()
                    try await release.execute()
                    return nil
                }.eraseToAnyUnitOfWork()
            }
        let keychain = MockKeychain()
        given(keychain).data(account: .any).willReturn(nil)
        let gate = DataKeyCreationGate(held: true)

        await #expect(throws: CancellationError.self) {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                let sut = Container.dataKeySharing()
                let pass = Task { try await sut.run().execute() }
                try await reached.execute()
                pass.cancel()
                _ = try await pass.value
            }
        }

        #expect(gate.isHeld)
        verify(database).createZone().called(.never)
        verify(database).save(.any).called(.never)
    }

    @Test func aZoneReadICloudCancelledThrowsCancellationErrorAndLeavesTheGateHeld() async throws {
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce { DeferredTask<Bool> { true }.eraseToAnyUnitOfWork() }
            .records().willProduce { DeferredTask<KeyRecords?> { throw CKError(.operationCancelled) }.eraseToAnyUnitOfWork() }
        let keychain = MockKeychain()
        given(keychain).data(account: .any).willReturn(nil)
        let gate = DataKeyCreationGate(held: true)

        await #expect(throws: CancellationError.self) {
            try await withTestContainer {
                Container.envelopeEncryptionKeychain.register { keychain }
                Container.keySharingDatabase.register { database }
                Container.dataKeyCreationGate.register { gate }
                Container.dataKeyStore.useProduction()
                Container.dataKeySharing.useProduction()
                Container.keySharingClock.register { AnyClock(TestClock()) }
                _ = try await Container.dataKeySharing().run().execute()
            }
        }

        #expect(gate.isHeld)
        verify(database).createZone().called(.never)
    }

    @Test func aPassCancelledWhileWaitingItsTurnNeverRuns() async throws {
        let reached = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let calls = LockIsolated(0)
        let database = MockKeySharingDatabase()
        given(database).accountIsAvailable().willProduce {
            let call = calls.withValue { count in
                count += 1
                return count
            }
            return DeferredTask<Bool> {
                if call == 1 {
                    try? reached.send()
                    try await release.execute()
                }
                return false
            }.eraseToAnyUnitOfWork()
        }
        let keychain = MockKeychain()
        given(keychain).data(account: .any).willReturn(nil)
        let gate = DataKeyCreationGate(held: true)
        let expectedFirst = KeySharingOutcome.localOnly
        let expectedCalls = 1

        let (actualFirst, secondResult) = try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.register { gate }
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            Container.keySharingClock.register { AnyClock(TestClock()) }
            let sut = Container.dataKeySharing()
            let first = Task { try await sut.run().execute() }
            try await reached.execute()
            let second = Task { try await sut.run().execute() }
            second.cancel()
            try release.send()
            return (try await first.value, await second.result)
        }

        #expect(actualFirst == expectedFirst)
        #expect(throws: CancellationError.self) { try secondResult.get() }
        #expect(calls.value == expectedCalls)
    }

    // Nothing outside the key sharing can see a pass waiting its turn, so the test gives the second
    // pass a bounded time to make its first call while the first pass stands in its zone's making,
    // and that wait is meant to run out: a second pass that weren't queued makes its call in
    // microseconds. Only then is the first pass let go.
    @Test func aSecondPassStartsOnlyOnceTheFirstHasSavedAndMakesNoZoneOfItsOwn() async throws {
        let reached = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let zone = LockIsolated<KeyRecords?>(nil)
        let calls = LockIsolated<[String]>([])
        let database = MockKeySharingDatabase()
        given(database)
            .accountIsAvailable().willProduce {
                DeferredTask<Bool> {
                    calls.withValue { $0.append("accountIsAvailable") }
                    return true
                }.eraseToAnyUnitOfWork()
            }
            .records().willProduce {
                DeferredTask<KeyRecords?> {
                    calls.withValue { $0.append("records") }
                    return zone.value
                }.eraseToAnyUnitOfWork()
            }
            .createZone().willProduce {
                DeferredTask<Void> {
                    calls.withValue { $0.append("createZone") }
                    try? reached.send()
                    try await release.execute()
                    zone.withValue { $0 = $0 ?? KeyRecords(devices: [], wrappedKeys: []) }
                }.eraseToAnyUnitOfWork()
            }
            .save(.any).willProduce { records in
                DeferredTask<Void> {
                    calls.withValue { $0.append("save") }
                    try zone.withValue { current in
                        guard let held = current else { throw KeySharingError.zoneMissing }
                        current = KeyRecords(devices: held.devices + records.devices, wrappedKeys: held.wrappedKeys + records.wrappedKeys)
                    }
                }.eraseToAnyUnitOfWork()
            }
        let items = KeychainItems()
        let keychain = MockKeychain()
        given(keychain)
            .data(account: .any).willProduce { account in items[account] }
            .add(.any, account: .any).willProduce { data, account throws(KeychainError) in
                guard items[account] == nil else { throw .duplicateItem }
                items[account] = data
            }
        let gate = DataKeyCreationGate(held: true)
        let expectedCalls = ["accountIsAvailable", "records", "createZone", "save", "accountIsAvailable", "records"]
        let expectedOutcomes: [KeySharingOutcome] = [.shared, .shared]

        let (actualOutcomes, secondCalledMeanwhile) = try await withTestContainer {
            Container.envelopeEncryptionKeychain.register { keychain }
            Container.keySharingDatabase.register { database }
            Container.dataKeyCreationGate.register { gate }
            Container.keySharingClock.register { AnyClock(TestClock()) }
            Container.dataKeyStore.useProduction()
            Container.dataKeySharing.useProduction()
            let sut = Container.dataKeySharing()
            let first = Task { try await sut.run().execute() }
            try await reached.execute()
            let second = Task { try await sut.run().execute() }
            let secondCalledMeanwhile = (try? await wait(until: calls.value.count > 3, timeout: .milliseconds(200))) != nil
            try release.send()
            return ([try await first.value, try await second.value], secondCalledMeanwhile)
        }

        #expect(!secondCalledMeanwhile)
        #expect(actualOutcomes == expectedOutcomes)
        #expect(calls.value == expectedCalls)
        verify(database).createZone().called(.once)
    }
}
