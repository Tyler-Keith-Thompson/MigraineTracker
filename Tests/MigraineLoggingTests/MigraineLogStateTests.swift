import Foundation
import MigraineLog
import Testing
@testable import MigraineLogging

// The compare-exchange that ends a save, a removal or Undo's time: hosted, SwiftUI cancels the
// superseded task before the end of its work gets back to the screen (HomeViewUndoTests), so the
// rule for an end that gets back first is pinned here, with what each state shows.
@Suite
struct MigraineLogStateTests {
    @Test func aStateStillTheOneExpectedIsReplacedByTheOneDesired() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        var sut = MigraineLogState.logged(entry)
        let expectedState = MigraineLogState.kept(entry)

        let actualExchanged = sut.compareExchange(expected: .logged(entry), desired: .kept(entry))

        #expect(actualExchanged)
        #expect(sut == expectedState)
    }

    @Test func undoTappedBeforeItsTimeRunsOutIsLeftAsItIs() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        var sut = MigraineLogState.removing(entry)
        let expectedState = MigraineLogState.removing(entry)

        let actualExchanged = sut.compareExchange(expected: .logged(entry), desired: .kept(entry))

        #expect(!actualExchanged)
        #expect(sut == expectedState)
    }

    @Test func anotherMigraineTappedForBeforeUndosTimeRunsOutIsLeftAsItIs() {
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let second = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_380))
        var sut = MigraineLogState.saving(second)
        let expectedState = MigraineLogState.saving(second)

        let actualExchanged = sut.compareExchange(expected: .logged(first), desired: .kept(first))

        #expect(!actualExchanged)
        #expect(sut == expectedState)
    }

    // The same case holding another entry is a newer state, not the one the work was started for.
    @Test func theSameCaseWithAnotherEntryIsLeftAsItIs() {
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let second = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_380))
        var sut = MigraineLogState.logged(second)
        let expectedState = MigraineLogState.logged(second)

        let actualExchanged = sut.compareExchange(expected: .logged(first), desired: .kept(first))

        #expect(!actualExchanged)
        #expect(sut == expectedState)
    }

    @Test func onlyALoggedOrRemovedMigraineChangesTheLog() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let states: [MigraineLogState] = [
            .ready, .saving(entry), .logged(entry), .kept(entry), .removing(entry), .removed(entry), .notRemoved(entry), .failed(entry)
        ]
        let expected = [false, false, true, false, false, true, false, false]

        let actual = states.map(\.changesTheLog)

        #expect(actual == expected)
    }

    @Test func onlyASaveOrARemovalUnderWayIsBusy() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let states: [MigraineLogState] = [
            .ready, .saving(entry), .logged(entry), .kept(entry), .removing(entry), .removed(entry), .notRemoved(entry), .failed(entry)
        ]
        let expected = [false, true, false, false, true, false, false, false]

        let actual = states.map(\.isBusy)

        #expect(actual == expected)
    }

    @Test func undoShowsForALoggedMigraineAndOneBeingRemoved() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let states: [MigraineLogState] = [
            .ready, .saving(entry), .logged(entry), .kept(entry), .removing(entry), .removed(entry), .notRemoved(entry), .failed(entry)
        ]
        let expected: [MigraineEntry?] = [nil, nil, entry, nil, entry, nil, nil, nil]

        let actual = states.map(\.undoable)

        #expect(actual == expected)
    }

    @Test func aMigraineBeingSavedOrOfferedForUndoIsNotKept() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let states: [MigraineLogState] = [
            .ready, .saving(entry), .logged(entry), .kept(entry), .removing(entry), .removed(entry), .notRemoved(entry), .failed(entry)
        ]
        let expected: [MigraineEntry?] = [nil, entry, entry, nil, entry, nil, nil, nil]

        let actual = states.map(\.unkept)

        #expect(actual == expected)
    }

    @Test func theEndOfASaveOrARemovalAnswersATapAndUndosTimeRunningOutDoesNot() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let states: [MigraineLogState] = [
            .ready, .saving(entry), .logged(entry), .kept(entry), .removing(entry), .removed(entry), .notRemoved(entry), .failed(entry)
        ]
        let expected = [false, false, true, false, false, true, true, true]

        let actual = states.map(\.answersATap)

        #expect(actual == expected)
    }

    @Test func undoShowsForTenSeconds() {
        let expected = Duration.seconds(10)

        let actual = MigraineLogState.undoTime

        #expect(actual == expected)
    }
}
