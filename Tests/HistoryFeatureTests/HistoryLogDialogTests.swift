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

// In a regular width the dialog is a popover, which points at the view it is attached to (MT-140):
// attached to the list, it stood in the list's middle, away from the entry it asked about.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryLogDialogTests {
    @Test func theDeleteQuestionIsPresentedByTheDeleteButtonOfTheEntryAskedAboutAlone() async throws {
        try await withMainSerialExecutor {
            let migraine = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let headache = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_300_000), kind: .headache)
            let expectedTitle = "Delete this headache?"
            var actualTitle: String?
            var actualMigraineRowPresents = true

            let sut = DialogHost(entries: [migraine, headache])
            let inspection = sut.inspection
            try await ViewHosting.host(sut) {
                try await sut.inspection.inspect { view in
                    try view.findAll(DeleteEntryButton.self)[1].button().tap()
                }
                try await wait(
                    until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                    timeout: .seconds(5)
                )
                try await sut.inspection.inspect { view in
                    let buttons = view.findAll(DeleteEntryButton.self)
                    actualTitle = try buttons[1].confirmationDialog().title().string()
                    actualMigraineRowPresents = (try? buttons[0].confirmationDialog()) != nil
                }
            }

            #expect(actualTitle == expectedTitle)
            #expect(!actualMigraineRowPresents)
        }
    }
}

/// The log over the given entries, asking through its own state.
private struct DialogHost: View {
    let entries: [MigraineEntry]
    let inspection = Inspection<Self>()
    @State private var asking: MigraineEntry?

    var body: some View {
        HistoryLog(
            state: .constant(.entries(entries)),
            filter: .constant(.all),
            asking: $asking,
            deletion: .constant(.idle),
            addition: .constant(.ready),
            triggers: TriggerEditor(
                editing: .constant(.closed),
                naming: .constant(nil),
                log: MockMigraineLogStore(),
                reload: { },
                lost: LostMigraines(),
                notes: LogNotes(change: .constant(.closed), deletion: .constant(.idle), editing: .constant(.closed)),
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
