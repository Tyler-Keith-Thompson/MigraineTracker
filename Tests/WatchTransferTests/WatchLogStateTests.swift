import Foundation
import MigraineLog
import Testing
import WatchTransfer

@Suite
struct WatchLogStateTests {
    @Test(arguments: [
        (WatchLogState.ready, false),
        (.saving(MigraineEntry(start: Date(timeIntervalSince1970: 1))), true),
        (.logged(MigraineEntry(start: Date(timeIntervalSince1970: 1))), false),
        (.kept(MigraineEntry(start: Date(timeIntervalSince1970: 1))), false),
        (.removing(MigraineEntry(start: Date(timeIntervalSince1970: 1))), true),
        (.removed(MigraineEntry(start: Date(timeIntervalSince1970: 1))), false),
        (.notRemoved(MigraineEntry(start: Date(timeIntervalSince1970: 1))), false),
        (.failed(MigraineEntry(start: Date(timeIntervalSince1970: 1))), false)
    ])
    func onlySavingAndRemovingAreBusy(_ state: WatchLogState, _ expected: Bool) {
        let actual = state.isBusy

        #expect(actual == expected)
    }

    @Test func undoShowsForALoggedMigraineAndOneBeingRemoved() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let states: [WatchLogState] = [
            .ready, .saving(entry), .logged(entry), .kept(entry), .removing(entry), .removed(entry), .notRemoved(entry), .failed(entry)
        ]
        let expected: [MigraineEntry?] = [nil, nil, entry, nil, entry, nil, nil, nil]

        let actual = states.map(\.undoable)

        #expect(actual == expected)
    }

    @Test func compareExchangeReplacesTheStateItExpects() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        var sut = WatchLogState.logged(entry)

        let actual = sut.compareExchange(expected: .logged(entry), desired: .kept(entry))

        #expect(actual)
        #expect(sut == .kept(entry))
    }

    @Test func compareExchangeLeavesAnotherStateAlone() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        var sut = WatchLogState.removing(entry)

        let actual = sut.compareExchange(expected: .logged(entry), desired: .kept(entry))

        #expect(!actual)
        #expect(sut == .removing(entry))
    }
}
