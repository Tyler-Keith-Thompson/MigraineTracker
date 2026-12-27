import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Testing

// When an entry was last changed, as the log reads it back: the default store, kept in memory. What an
// entry sealed before the log kept that time reads as is in the sealing tests.
@Suite(.timeLimit(.minutes(1)))
struct MigraineEntryChangedAtTests {
    // An entry backdated by years was changed when it was logged, not when it started.
    @Test func anEntryReadsBackWithWhenItWasLogged() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)

            let sut = Container.migraineLogStore()
            let before = Date()
            try await sut.append(entry).execute()
            let after = Date()
            let read = try await sut.entries(in: interval).execute()
            let actual = try #require(read.first?.changedAt)

            #expect(entry.changedAt == nil)
            #expect((before ... after).contains(actual))
        }
    }

    @Test(arguments: ["triggers", "start", "kind"])
    func aChangeMovesWhenTheEntryWasChanged(what: String) async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            let before = Date()
            switch what {
            case "triggers": try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()
            case "start": try await sut.updateStart(of: entry, to: entry.start.addingTimeInterval(-3_600)).execute()
            default: try await sut.updateKind(of: entry, to: .headache).execute()
            }
            let after = Date()
            let read = try await sut.entries(in: interval).execute()
            let actual = try #require(read.first?.changedAt)

            #expect((before ... after).contains(actual))
        }
    }

    // The time is the log's, not the person's: an entry read back is the entry they gave.
    @Test func whenAnEntryWasChangedMakesItNoOtherEntry() {
        let id = UUID()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let given = MigraineEntry(id: id, start: start, end: nil, severity: nil)
        let read = MigraineEntry(id: id, start: start, end: nil, severity: nil, changedAt: start.addingTimeInterval(60))

        #expect(given == read)
        #expect(Set([given, read]).count == 1)
    }

    // Every other field tells two entries apart.
    @Test func entriesThatDifferInAnyFieldGivenDiffer() {
        let id = UUID()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(3_600)
        let entry = MigraineEntry(id: id, start: start, end: end, severity: .mild, kind: .migraine, triggers: Triggers([.stress]))
        let others = [
            MigraineEntry(id: UUID(), start: start, end: end, severity: .mild, kind: .migraine, triggers: Triggers([.stress])),
            MigraineEntry(id: id, start: end, end: end, severity: .mild, kind: .migraine, triggers: Triggers([.stress])),
            MigraineEntry(id: id, start: start, end: nil, severity: .mild, kind: .migraine, triggers: Triggers([.stress])),
            MigraineEntry(id: id, start: start, end: end, severity: .severe, kind: .migraine, triggers: Triggers([.stress])),
            MigraineEntry(id: id, start: start, end: end, severity: .mild, kind: .headache, triggers: Triggers([.stress])),
            MigraineEntry(id: id, start: start, end: end, severity: .mild, kind: .migraine, triggers: Triggers())
        ]

        #expect(others.allSatisfy { $0 != entry })
    }
}
