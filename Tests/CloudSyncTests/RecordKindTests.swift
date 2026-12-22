import CloudSync
import Foundation
import PressureHistory
import Testing

// Which records this version reads, as their payloads say once opened: its own kinds, in a layout
// no later than it writes.
@Suite
struct RecordKindTests {
    @Test(arguments: [(PressureHistoryRecord.Kind.reading, RecordKind.reading), (.hourly, .hourly)])
    func eachHistoryKindTravelsAsItsOwnKind(kind: PressureHistoryRecord.Kind, expected: RecordKind) {
        let actual = RecordKind(kind)

        #expect(actual == expected)
    }

    @Test(arguments: [(RecordKind.reading, 6), (.hourly, 2), (.entry, 4), (.hunch, 1)])
    func eachKindIsWrittenInItsStoresLayout(kind: RecordKind, expected: Int) {
        let actual = kind.layout

        #expect(actual == expected)
    }

    @Test(arguments: RecordKind.allCases)
    func aKindInItsLayoutOrAnEarlierOneIsRead(kind: RecordKind) {
        let expected: [RecordKind?] = [kind, kind]

        let actual = [kind.layout, kind.layout - 1].map { layout in
            RecordKind.reads(SyncEnvelope.Opened(kind: kind.rawValue, layout: layout, hour: 0, sealed: Data()))
        }

        #expect(actual == expected)
    }

    @Test(arguments: RecordKind.allCases)
    func aKindInALaterLayoutIsNotRead(kind: RecordKind) {
        let actual = RecordKind.reads(SyncEnvelope.Opened(kind: kind.rawValue, layout: kind.layout + 1, hour: 0, sealed: Data()))

        #expect(actual == nil)
    }

    @Test func aKindThisVersionDoesNotKnowIsNotRead() {
        let actual = RecordKind.reads(SyncEnvelope.Opened(kind: "sleep", layout: 1, hour: 0, sealed: Data()))

        #expect(actual == nil)
    }
}
