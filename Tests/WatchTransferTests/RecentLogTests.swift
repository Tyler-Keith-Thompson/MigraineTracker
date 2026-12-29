import Foundation
import MigraineLog
import Testing
import WatchTransfer

// 1_797_346_800 is 2026-12-15T15:00Z; a failure is told of for 7,200 seconds.
@Suite
struct RecentLogTests {
    @Test(arguments: [(-7_201.0, false), (-7_200, true), (0, true), (7_200, true), (7_201, false)])
    func aFailureIsToldOfForTwoHours(age: TimeInterval, expected: Bool) {
        let start = Date(timeIntervalSince1970: 1_797_346_800)
        let sut = RecentLog(unsaved: MigraineEntry(start: start, kind: .headache))

        let actual = sut.isUnsaved(.headache, at: start.addingTimeInterval(age))

        #expect(actual == expected)
    }

    @Test func aFailureIsToldOfForItsKindAlone() {
        let start = Date(timeIntervalSince1970: 1_797_346_800)
        let sut = RecentLog(unsaved: MigraineEntry(start: start, kind: .headache))

        let actual = sut.isUnsaved(.migraine, at: start)

        #expect(!actual)
    }

    @Test func withNothingUnsavedThereIsNoFailure() {
        let sut = RecentLog()

        let actual = sut.isUnsaved(.migraine, at: Date(timeIntervalSince1970: 1_797_346_800))

        #expect(!actual)
    }
}
