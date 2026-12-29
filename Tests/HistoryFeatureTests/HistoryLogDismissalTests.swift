import Afluent
import Announcements
import AfluentTesting
import ConcurrencyExtras
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import SwiftUI
import Testing
import ViewInspector
@testable import AllWeatherChart
@testable import HistoryFeature

// SwiftUI closes the confirmation dialog after Delete's action through the binding it was presented
// with, and on a device that binding reads what was bound as it stood when it was made (MT-138: the
// log showed the dismissal reading the question again after Delete had started the removal).
// ViewInspector reads a binding live, so these tests give the log a deletion binding that reads as
// of the last update, which the test makes by hand, as SwiftUI's did.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryLogDismissalTests {
    @Test func theDialogsDismissalAfterDeleteLeavesTheDeletionDeletesStarted() async throws {
        try await withMainSerialExecutor {
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let deletion = SnapshotDeletion()
            let expected = HistoryView.Deletion.deleting(entry)

            let sut = SnapshotDeletionHost(entry: entry, deletion: deletion)
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            try await ViewHosting.host(sut) {
                try await sut.inspection.inspect { view in
                    try view.find(button: "Delete").tap()
                }
                // The view's next update, which reads what was written since.
                deletion.shown = deletion.written
                try await wait(
                    until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                    timeout: .seconds(5)
                )
                try await sut.inspection.inspect { view in
                    let dialog = try view.find(ViewType.ConfirmationDialog.self)
                    try dialog.find(button: "Delete").tap()
                    try dialog.dismiss()
                }
            }

            #expect(deletion.written == expected)
        }
    }
}

/// A deletion whose reads return what was written as of the last update the test makes.
@MainActor
private final class SnapshotDeletion {
    var written = HistoryView.Deletion.idle
    var shown = HistoryView.Deletion.idle
}

/// The log over one entry, its deletion bound to a ``SnapshotDeletion``.
private struct SnapshotDeletionHost: View {
    let entry: MigraineEntry
    let deletion: SnapshotDeletion
    let inspection = Inspection<Self>()
    @State private var asking: MigraineEntry?

    var body: some View {
        HistoryLog(
            state: .constant(.entries([entry])),
            filter: .constant(.all),
            asking: $asking,
            deletion: Binding { deletion.shown } set: { deletion.written = $0 },
            addition: .constant(.ready),
            triggers: TriggerEditor(
                editing: .constant(.closed),
                naming: .constant(nil),
                log: MockMigraineLogStore(),
                reload: { },
                lost: LostMigraines(),
                notes: LogNotes(
                    change: .constant(.closed),
                    deletion: Binding { deletion.shown } set: { deletion.written = $0 },
                    editing: .constant(.closed)
                ),
                announcements: MockAnnouncementService()
            ),
            changes: EntryEditor(
                change: .constant(.closed),
                addition: .constant(.ready),
                log: MockMigraineLogStore(),
                health: MockHealthService(),
                records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: MockPendingHealthRemovals()),
                lost: LostMigraines(),
                queue: SerialTaskQueue(),
                now: Date(timeIntervalSince1970: 1_797_349_920),
                reload: { },
                triggers: TriggerEditor(
                    editing: .constant(.closed), naming: .constant(nil), log: MockMigraineLogStore(), reload: { }, lost: LostMigraines(),
                    notes: LogNotes(change: .constant(.closed), deletion: .constant(.idle), editing: .constant(.closed)),
                    announcements: MockAnnouncementService()
                ),
                dates: EntryDateStyles(locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt),
                announcements: MockAnnouncementService()
            ),
            dates: EntryDateStyles(locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt)
        )
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }
}
