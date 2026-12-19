import CloudSync
import Foundation
import Testing

// What the sync engine's events leave for the next fetch or send to take, and which engine's
// events count: the events as values, each from an engine the test makes, as no test can make
// CloudKit's engine.
@Suite
struct SyncEngineEventsTests {
    final class Engine {}

    @Test func theCurrentEnginesEventsAreTakenByTheNextFetch() throws {
        let engine = Engine()
        let record = CloudRecord(name: "a", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
        var sut = SyncEngineEvents(engine: engine)
        let expected = FetchedChanges(records: [record], zoneDeleted: true, state: Data("2".utf8))
        let expectedFields = ["a": Data([9])]
        let expectedAfter = FetchedChanges(records: [], zoneDeleted: false, state: nil)

        sut.fetched([.init(name: "a", systemFields: Data([9]), record: record)], by: engine)
        let deleted = sut.zoneDeleted(by: engine)
        sut.fetched([.init(name: "a", systemFields: Data([9]), record: record)], by: engine)
        sut.stateUpdated(Data("2".utf8), by: engine)
        let actual = try sut.takeFetched()
        let actualAfter = try sut.takeFetched()

        #expect(deleted)
        #expect(actual == expected)
        #expect(sut.systemFields == expectedFields)
        #expect(actualAfter == expectedAfter)
    }

    // An engine stopped, or replaced after the account changed, may still deliver what it had
    // under way: none of it counts.
    @Test func anotherEnginesEventsArePassedOver() throws {
        let current = Engine()
        let stopped = Engine()
        let record = CloudRecord(name: "a", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
        var sut = SyncEngineEvents(engine: current)
        let expected = FetchedChanges(records: [], zoneDeleted: false, state: nil)

        sut.fetched([.init(name: "a", systemFields: Data([9]), record: record)], by: stopped)
        let deleted = sut.zoneDeleted(by: stopped)
        sut.stateUpdated(Data("stale".utf8), by: stopped)
        sut.accountChanged(by: stopped)
        let actual = try sut.takeFetched()

        #expect(!deleted)
        #expect(actual == expected)
        #expect(sut.systemFields.isEmpty)
        #expect(!sut.isCurrent(stopped))
        #expect(sut.isCurrent(current))
    }

    @Test func withNoEngineEveryEventIsPassedOver() throws {
        let engine = Engine()
        var sut = SyncEngineEvents<Engine>()
        let expected = FetchedChanges(records: [], zoneDeleted: false, state: nil)

        sut.stateUpdated(Data("1".utf8), by: engine)
        let actual = try sut.takeFetched()

        #expect(actual == expected)
        #expect(!sut.isCurrent(engine))
    }

    // The engine fetches on its own between calls, and its state then covers what it fetched: a
    // send hands both back, so they are kept together or not at all.
    @Test func aSendHandsBackWhatWasFetchedMeanwhileWithTheStateThatCoversIt() throws {
        let engine = Engine()
        let fetched = CloudRecord(name: "b", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
        var sut = SyncEngineEvents(engine: engine)
        let expected = SentChanges(saved: ["a"], conflicts: [], failures: [], fetched: [fetched], zoneDeleted: true, state: Data("3".utf8))
        let expectedFetchedAfter = FetchedChanges(records: [], zoneDeleted: false, state: nil)

        sut.fetched([.init(name: "b", systemFields: Data([9]), record: fetched)], by: engine)
        _ = sut.zoneDeleted(by: engine)
        sut.stateUpdated(Data("3".utf8), by: engine)
        sut.saved = ["a"]
        let actual = try sut.takeSent()
        let actualFetchedAfter = try sut.takeFetched()

        #expect(actual == expected)
        #expect(actualFetchedAfter == expectedFetchedAfter)
    }

    @Test func aSendThatSavedNothingThrowsItsFirstFailureAndLeavesWhatWasFetchedForTheNextCall() throws {
        let engine = Engine()
        let fetched = CloudRecord(name: "b", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
        var sut = SyncEngineEvents(engine: engine)
        let expected = FetchedChanges(records: [fetched], zoneDeleted: false, state: Data("3".utf8))

        sut.fetched([.init(name: "b", systemFields: Data([9]), record: fetched)], by: engine)
        sut.stateUpdated(Data("3".utf8), by: engine)
        sut.failures = [.networkFailure, .quotaExceeded]
        #expect(throws: RecordSyncError.networkFailure) { try sut.takeSent() }
        let actual = try sut.takeFetched()

        #expect(actual == expected)
        #expect(sut.failures.isEmpty)
    }

    @Test func anAccountChangeFailsTheNextFetchAndSendAndForgetsWhatCame() {
        let engine = Engine()
        let fetched = CloudRecord(name: "b", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
        var sut = SyncEngineEvents(engine: engine)

        sut.fetched([.init(name: "b", systemFields: Data([9]), record: fetched)], by: engine)
        sut.outgoing = ["c": fetched]
        sut.accountChanged(by: engine)

        #expect(throws: RecordSyncError.accountChanged) { try sut.takeFetched() }
        #expect(throws: RecordSyncError.accountChanged) { try sut.takeSent() }
        #expect(sut.systemFields.isEmpty)
        #expect(sut.outgoing.isEmpty)
        #expect(sut.isCurrent(engine))
    }

    // A record iCloud holds that isn't one of ours still gives its system fields, and nothing else.
    @Test func aRecordThatIsNotOursKeepsOnlyItsSystemFields() throws {
        let engine = Engine()
        var sut = SyncEngineEvents(engine: engine)
        let expected = FetchedChanges(records: [], zoneDeleted: false, state: nil)
        let expectedFields = ["other": Data([9])]

        sut.fetched([.init(name: "other", systemFields: Data([9]), record: nil)], by: engine)
        let actual = try sut.takeFetched()

        #expect(actual == expected)
        #expect(sut.systemFields == expectedFields)
    }
}
