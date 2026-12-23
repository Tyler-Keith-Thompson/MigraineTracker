import Foundation
import MigraineLog
import Testing
@testable import MigraineLogging

@Suite
struct UnkeptMigrainesTests {
    @Test func anEntryRecordedOnceIsInserted() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_379_200))
        let sut = UnkeptMigraines()

        let actual = sut.insert(entry)

        #expect(actual)
        #expect(sut.contains(entry.id))
    }

    // Two answers to one question log one entry: the second finds it recorded.
    @Test func anEntryAlreadyRecordedIsNotInsertedAgain() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_379_200))
        let sut = UnkeptMigraines()
        sut.insert(entry)

        let actual = sut.insert(entry)

        #expect(!actual)
    }

    @Test func anEntryTakenOutCanBeRecordedAgain() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_379_200))
        let sut = UnkeptMigraines()
        sut.insert(entry)
        sut.remove(entry)

        let actual = sut.insert(entry)

        #expect(actual)
    }
}
