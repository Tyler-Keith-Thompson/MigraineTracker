import Foundation
import MigraineLog
import SwiftUI
import Testing
@testable import HomeFeature

// What Home pins with its main button, for each text size, height and whether an entry can be taken
// back, and what follows from it for the rest of the screen.
@Suite struct PinnedCompanionTests {
    @Test func atTheStandardSizesTheOtherKindIsPinnedUnderTheMainButtonOrBesideItInACompactHeight() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .migraine)

        #expect(PinnedCompanion(textSize: .xxxLarge, height: .regular, undoable: nil) == .otherKindUnder)
        #expect(PinnedCompanion(textSize: .xxxLarge, height: .regular, undoable: entry) == .otherKindUnder)
        #expect(PinnedCompanion(textSize: .xxxLarge, height: nil, undoable: entry) == .otherKindUnder)
        #expect(PinnedCompanion(textSize: .xxxLarge, height: .compact, undoable: nil) == .otherKindBeside)
        #expect(PinnedCompanion(textSize: .xxxLarge, height: .compact, undoable: entry) == .otherKindBeside)
    }

    @Test func atTheAccessibilitySizesUndoTakesTheOtherKindsPlaceWhileItShows() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .migraine)

        #expect(PinnedCompanion(textSize: .accessibility1, height: .regular, undoable: nil) == .otherKindOnOneLine)
        #expect(PinnedCompanion(textSize: .accessibility1, height: .regular, undoable: entry) == .undo(entry))
        #expect(PinnedCompanion(textSize: .accessibility5, height: nil, undoable: entry) == .undo(entry))
    }

    @Test func atTheAccessibilitySizesInACompactHeightOnlyTheMainButtonIsPinned() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .migraine)

        #expect(PinnedCompanion(textSize: .accessibility1, height: .compact, undoable: nil) == .nothing)
        #expect(PinnedCompanion(textSize: .accessibility5, height: .compact, undoable: entry) == .nothing)
    }

    @Test func theOtherKindScrollsOnlyWhileItIsNotPinned() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .migraine)

        #expect(PinnedCompanion.undo(entry).leavesOtherKindToScroll)
        #expect(PinnedCompanion.nothing.leavesOtherKindToScroll)
        #expect(!PinnedCompanion.otherKindUnder.leavesOtherKindToScroll)
        #expect(!PinnedCompanion.otherKindBeside.leavesOtherKindToScroll)
        #expect(!PinnedCompanion.otherKindOnOneLine.leavesOtherKindToScroll)
    }

    @Test func theCheckMarkIsLeftOutWhereUndoIsPinnedAndStaysOutOnceItsTimeIsUp() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .migraine)

        #expect(!PinnedCompanion.undo(entry).leavesRoomForCheckMark)
        #expect(!PinnedCompanion.otherKindOnOneLine.leavesRoomForCheckMark)
        #expect(PinnedCompanion.nothing.leavesRoomForCheckMark)
        #expect(PinnedCompanion.otherKindUnder.leavesRoomForCheckMark)
        #expect(PinnedCompanion.otherKindBeside.leavesRoomForCheckMark)
    }
}
