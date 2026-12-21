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
        let expected = FetchedChanges(records: [record], zoneDeleted: true, state: Data("2".utf8), systemFields: ["a": Data([9])])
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
        let expected = SentChanges(
            saved: ["a"],
            conflicts: [],
            failures: [],
            fetched: [fetched],
            zoneDeleted: true,
            state: Data("3".utf8),
            systemFields: ["b": Data([9])]
        )
        let expectedFetchedAfter = FetchedChanges(records: [], zoneDeleted: false, state: nil)

        _ = sut.zoneDeleted(by: engine)
        sut.fetched([.init(name: "b", systemFields: Data([9]), record: fetched)], by: engine)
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
        let expected = FetchedChanges(records: [fetched], zoneDeleted: false, state: Data("3".utf8), systemFields: ["b": Data([9])])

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
        let expected = FetchedChanges(records: [], zoneDeleted: false, state: nil, systemFields: ["other": Data([9])])
        let expectedFields = ["other": Data([9])]

        sut.fetched([.init(name: "other", systemFields: Data([9]), record: nil)], by: engine)
        let actual = try sut.takeFetched()

        #expect(actual == expected)
        #expect(sut.systemFields == expectedFields)
    }

    // After a relaunch the engine has learned nothing yet: a record goes with the system fields
    // the sync kept from an earlier launch, unless this launch learned newer ones.
    @Test func aSendCarriesTheFieldsLearnedThisLaunchElseThoseKeptFromAnEarlierOne() {
        let engine = Engine()
        let learned = CloudRecord(name: "a", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
        let kept = CloudRecord(name: "b", layout: 1, keyIdentifier: Data([1]), payload: Data([3]))
        let unknown = CloudRecord(name: "c", layout: 1, keyIdentifier: Data([1]), payload: Data([4]))
        var sut = SyncEngineEvents(engine: engine)
        let expectedFields = ["a": Data([9]), "b": Data([7])]
        let expectedOutgoing = ["a": learned, "b": kept, "c": unknown]

        sut.fetched([.init(name: "a", systemFields: Data([9]), record: learned)], by: engine)
        sut.willSend([learned, kept, unknown], systemFields: ["a": Data([8]), "b": Data([7])])

        #expect(sut.systemFields == expectedFields)
        #expect(sut.outgoing == expectedOutgoing)
    }

    // What iCloud told of each record, saved or answered with its own version, goes back with the
    // send, so the sync can keep it between launches.
    @Test func aSendHandsBackTheSystemFieldsOfWhatWasSavedOrConflicted() throws {
        let engine = Engine()
        let mine = CloudRecord(name: "a", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
        let theirs = CloudRecord(name: "b", layout: 1, keyIdentifier: Data([1]), payload: Data([3]))
        var sut = SyncEngineEvents(engine: engine)
        let expected = SentChanges(
            saved: ["a"],
            conflicts: [theirs],
            failures: [],
            state: nil,
            systemFields: ["a": Data([9]), "b": Data([8])],
            deletions: ["c"]
        )
        let expectedAfter = SentChanges(saved: ["a"], conflicts: [], failures: [], state: nil, systemFields: ["a": Data([10])])

        sut.willSend([mine, theirs], systemFields: [:])
        sut.saved("a", systemFields: Data([9]))
        sut.conflicted("b", systemFields: Data([8]), record: theirs)
        sut.notHeld("c")
        let actual = try sut.takeSent()
        // Missing when sent again, then saved anew: only the new fields count.
        sut.notHeld("a")
        sut.saved("a", systemFields: Data([10]))
        let actualAfter = try sut.takeSent()

        #expect(actual == expected)
        #expect(sut.outgoing.isEmpty)
        #expect(actualAfter == expectedAfter)
    }

    // A record iCloud no longer holds, deleted from the zone or missing when it was sent, has no
    // system fields to carry any more.
    @Test func aRecordICloudDoesNotHoldIsHandedBackAsDeletedAndItsFieldsForgotten() throws {
        let engine = Engine()
        let stopped = Engine()
        let record = CloudRecord(name: "a", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
        var sut = SyncEngineEvents(engine: engine)
        let expected = FetchedChanges(records: [record], zoneDeleted: false, state: nil, deletions: ["a", "b"])
        let expectedFields: [String: Data] = [:]
        let expectedStale = FetchedChanges(records: [], zoneDeleted: false, state: nil, systemFields: ["c": Data([7])])
        let expectedStaleFields = ["c": Data([7])]

        sut.fetched([.init(name: "a", systemFields: Data([9]), record: record)], by: engine)
        sut.saved("b", systemFields: Data([8]))
        sut.fetchedDeletions(["a"], by: engine)
        sut.notHeld("b")
        let actual = try sut.takeFetched()
        let actualFields = sut.systemFields
        sut.fetched([.init(name: "c", systemFields: Data([7]), record: nil)], by: engine)
        sut.fetchedDeletions(["c"], by: stopped)
        let actualStale = try sut.takeFetched()

        #expect(actual == expected)
        #expect(actualFields == expectedFields)
        #expect(actualStale == expectedStale)
        #expect(sut.systemFields == expectedStaleFields)
    }

    // The zone went, and every version iCloud held with it: nothing learned before counts.
    @Test func aDeletedZoneForgetsTheSystemFieldsLearnedAndTheDeletionsFound() throws {
        let engine = Engine()
        var sut = SyncEngineEvents(engine: engine)
        let expected = FetchedChanges(records: [], zoneDeleted: true, state: nil)

        sut.saved("a", systemFields: Data([9]))
        sut.notHeld("b")
        _ = sut.zoneDeleted(by: engine)
        let actual = try sut.takeFetched()

        #expect(actual == expected)
        #expect(sut.systemFields.isEmpty)
    }

    // A record fetched from the zone before it went is the old zone's: taken in, it would mark the
    // device's own copy as one iCloud holds, which then never goes to the zone made again. What is
    // fetched after the deletion is the new zone's, and counts.
    @Test func aDeletedZoneForgetsTheRecordsFetchedBeforeIt() throws {
        let engine = Engine()
        let before = CloudRecord(name: "a", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
        let after = CloudRecord(name: "b", layout: 1, keyIdentifier: Data([1]), payload: Data([3]))
        var sut = SyncEngineEvents(engine: engine)
        let expectedFetch = FetchedChanges(records: [after], zoneDeleted: true, state: nil, systemFields: ["b": Data([8])])
        let expectedSend = SentChanges(saved: ["c"], conflicts: [], failures: [], zoneDeleted: true, state: nil)

        sut.fetched([.init(name: "a", systemFields: Data([9]), record: before)], by: engine)
        _ = sut.zoneDeleted(by: engine)
        sut.fetched([.init(name: "b", systemFields: Data([8]), record: after)], by: engine)
        let actualFetch = try sut.takeFetched()
        sut.fetched([.init(name: "a", systemFields: Data([9]), record: before)], by: engine)
        _ = sut.zoneDeleted(by: engine)
        sut.saved = ["c"]
        let actualSend = try sut.takeSent()

        #expect(actualFetch == expectedFetch)
        #expect(actualSend == expectedSend)
    }

    // CloudKit may answer a conflict without iCloud's version: the record is dropped from the send
    // and nothing is learned.
    @Test func aConflictWithoutICloudsVersionLearnsNothing() throws {
        let engine = Engine()
        let record = CloudRecord(name: "a", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
        var sut = SyncEngineEvents(engine: engine)
        let expected = SentChanges(saved: [], conflicts: [], failures: [], state: nil)

        sut.willSend([record], systemFields: [:])
        sut.conflicted("a", systemFields: nil, record: nil)
        let actual = try sut.takeSent()

        #expect(actual == expected)
        #expect(sut.outgoing.isEmpty)
        #expect(sut.systemFields.isEmpty)
    }
}
