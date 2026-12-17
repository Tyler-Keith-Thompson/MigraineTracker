import Foundation
import MigraineLog
import Testing
@testable import HomeFeature

// The compare-exchange that ends a save, a removal or Undo's time: hosted, SwiftUI cancels the
// superseded task before the end of its work gets back to the screen (HomeViewUndoTests), so the
// rule for an end that gets back first is pinned here.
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
        let states: [MigraineLogState] = [.ready, .saving(entry), .logged(entry), .kept(entry), .removing(entry), .removed, .notRemoved, .failed]
        let expected = [false, false, true, false, false, true, false, false]

        let actual = states.map(\.changesTheLog)

        #expect(actual == expected)
    }
}
