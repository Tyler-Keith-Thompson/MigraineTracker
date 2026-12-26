import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Testing
@testable import MigraineLogging

// Where an entry's triggers stand, and the save each selection waits on, with the log the real one
// in memory where it saves, and a mock where it must fail.
@Suite(.timeLimit(.minutes(1)))
struct TriggerSelectionTests {
    @Test func aSavedSelectionShowsTheEntrysTriggersWithTheTogglesOn() {
        let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1), end: nil, severity: nil, triggers: Triggers([.stress]))
        let expected = Triggers([.stress])

        let sut = TriggerSelection.saved(entry)

        #expect(sut.shown == expected)
        #expect(sut.entry == entry)
        #expect(!sut.isSaving)
        #expect(!sut.failed)
    }

    @Test func aSavingSelectionShowsTheTriggersBeingSavedWithTheTogglesOff() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = Triggers([.alcohol])

        let sut = TriggerSelection.saving(entry, Triggers([.alcohol]))

        #expect(sut.shown == expected)
        #expect(sut.entry == entry)
        #expect(sut.isSaving)
        #expect(!sut.failed)
    }

    @Test func aSelectionNotSavedShowsTheEntrysTriggersAndSaysSo() {
        let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1), end: nil, severity: nil, triggers: Triggers([.period]))
        let expected = Triggers([.period])

        let sut = TriggerSelection.notSaved(entry)

        #expect(sut.shown == expected)
        #expect(sut.entry == entry)
        #expect(!sut.isSaving)
        #expect(sut.failed)
    }

    @Test func aSelectionJustSavedShowsTheEntrysTriggersWithTheTogglesOn() {
        let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1), end: nil, severity: nil, triggers: Triggers([.stress]))
        let expected = Triggers([.stress])

        let sut = TriggerSelection.changed(entry)

        #expect(sut.shown == expected)
        #expect(sut.entry == entry)
        #expect(!sut.isSaving)
        #expect(!sut.failed)
    }

    @Test func choosingTriggersAfterOnesJustSavedSavesThem() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = TriggerSelection.saving(entry, Triggers([.caffeine]))

        let actual = TriggerSelection.changed(entry).choosing(Triggers([.caffeine]))

        #expect(actual == expected)
    }

    @Test func choosingTriggersFromASavedSelectionSavesThem() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = TriggerSelection.saving(entry, Triggers([.caffeine]))

        let actual = TriggerSelection.saved(entry).choosing(Triggers([.caffeine]))

        #expect(actual == expected)
    }

    @Test func choosingTriggersAfterAFailureTriesAgain() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = TriggerSelection.saving(entry, Triggers([.caffeine]))

        let actual = TriggerSelection.notSaved(entry).choosing(Triggers([.caffeine]))

        #expect(actual == expected)
    }

    @Test func choosingTheTriggersTheEntryHoldsSavesNothingAndClearsWhatTheLastSaveEndedIn() {
        let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1), end: nil, severity: nil, triggers: Triggers([.stress]))
        let expected = TriggerSelection.saved(entry)

        let afterSaved = TriggerSelection.saved(entry).choosing(Triggers([.stress]))
        let afterChanged = TriggerSelection.changed(entry).choosing(Triggers([.stress]))
        let afterFailure = TriggerSelection.notSaved(entry).choosing(Triggers([.stress]))

        #expect(afterSaved == expected)
        #expect(afterChanged == expected)
        #expect(afterFailure == expected)
    }

    @Test func choosingWhileASaveRunsChangesNothing() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = TriggerSelection.saving(entry, Triggers([.stress]))

        let actual = TriggerSelection.saving(entry, Triggers([.stress])).choosing(Triggers([.alcohol]))

        #expect(actual == expected)
    }

    @Test func aSelectionStillTheOneExpectedGivesWayToTheOutcome() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let saving = TriggerSelection.saving(entry, Triggers([.stress]))
        let desired = TriggerSelection.saved(entry.replacingTriggers(with: Triggers([.stress])))
        var sut = saving

        let actualExchanged = sut.compareExchange(expected: saving, desired: desired)

        #expect(actualExchanged)
        #expect(sut == desired)
    }

    @Test func aSelectionMovedOnKeepsItsPlace() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let current = TriggerSelection.saved(other)
        var sut = current

        let actualExchanged = sut.compareExchange(expected: .saving(entry, Triggers([.stress])), desired: .saved(entry))

        #expect(!actualExchanged)
        #expect(sut == current)
    }

    @Test func aSaveKeepsTheTriggersInTheLogAndEndsChangedToThem() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let log = Container.migraineLogStore()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
            try await log.append(entry).execute()
            let triggers = Triggers([.poorSleep], other: try TriggerName("Perfume"))
            let expectedSelection = TriggerSelection.changed(entry.replacingTriggers(with: triggers))
            let expectedEntries = [entry.replacingTriggers(with: triggers)]

            let actual = await TriggerSelection.saving(entry, triggers).outcome(log: log)

            let actualEntries = try await log.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expectedSelection)
            #expect(actualEntries == expectedEntries)
        }
    }

    @Test(arguments: [
        MigraineLogError.entryNotFound, .cannotSave, .cannotFetch, .cannotOpenStore, .damagedEntry, .wrongDataKey,
        .missingDataKey, .cannotUnwrapDataKey, .dataKeyUnavailable
    ])
    func aSaveTheLogRefusesEndsNotSavedWithTheEntryAsItWas(error: MigraineLogError) async {
        let log = MockMigraineLogStore()
        given(log).updateTriggers(of: .any, to: .any).willProduce { _, _ in
            DeferredTask { throw error }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1), end: nil, severity: nil, triggers: Triggers([.stress]))
        let expected = TriggerSelection.notSaved(entry)

        let actual = await TriggerSelection.saving(entry, Triggers([.alcohol])).outcome(log: log)

        #expect(actual == expected)
    }

    @Test func aSaveFailingWithAnErrorOfAnotherKindEndsNotSaved() async {
        struct Unexpected: Error {}
        let log = MockMigraineLogStore()
        given(log).updateTriggers(of: .any, to: .any).willProduce { _, _ in
            DeferredTask { throw Unexpected() }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = TriggerSelection.notSaved(entry)

        let actual = await TriggerSelection.saving(entry, Triggers([.alcohol])).outcome(log: log)

        #expect(actual == expected)
    }

    @Test(arguments: [
        TriggerSelection.saved(MigraineEntry(start: Date(timeIntervalSince1970: 1))),
        .changed(MigraineEntry(start: Date(timeIntervalSince1970: 1))),
        .notSaved(MigraineEntry(start: Date(timeIntervalSince1970: 1)))
    ])
    func aSelectionNotSavingWaitsOnNothing(sut: TriggerSelection) async {
        let log = MockMigraineLogStore()

        let actual = await sut.outcome(log: log)

        #expect(actual == nil)
        verify(log).updateTriggers(of: .any, to: .any).called(.never)
    }

    @Test func theSaveIsAskedForTheEntryAndTheTriggersChosen() async {
        let log = MockMigraineLogStore()
        given(log).updateTriggers(of: .any, to: .any).willProduce { _, _ in DeferredTask {}.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let triggers = Triggers([.strongSmell, .brightLight])

        _ = await TriggerSelection.saving(entry, triggers).outcome(log: log)

        verify(log).updateTriggers(of: .value(entry), to: .value(triggers)).called(.once)
    }

    // The screen's task is cancelled when it goes away; the save it started runs to the end anyway.
    @Test func aSaveRunsToTheEndWhenTheCallerIsCancelled() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let log = Container.migraineLogStore()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            try await log.append(entry).execute()
            let triggers = Triggers([.skippedMeal])
            let expected = [entry.replacingTriggers(with: triggers)]

            let caller = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await TriggerSelection.saving(entry, triggers).outcome(log: log)
            }
            _ = await caller.value

            let actual = try await log.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected)
        }
    }

    @Test(arguments: [
        (MigraineLogState.ready, false),
        (.saving(MigraineEntry(start: Date(timeIntervalSince1970: 1))), false),
        (.logged(MigraineEntry(start: Date(timeIntervalSince1970: 1))), true),
        (.kept(MigraineEntry(start: Date(timeIntervalSince1970: 1))), true),
        (.removing(MigraineEntry(start: Date(timeIntervalSince1970: 1))), false),
        (.removed(MigraineEntry(start: Date(timeIntervalSince1970: 1))), false),
        (.notRemoved(MigraineEntry(start: Date(timeIntervalSince1970: 1))), false),
        (.failed(MigraineEntry(start: Date(timeIntervalSince1970: 1))), false)
    ] as [(MigraineLogState, Bool)])
    func onlyAnEntryLoggedOrKeptOffersItsTriggers(state: MigraineLogState, offers: Bool) {
        let entry: MigraineEntry? = switch state {
        case .ready: nil
        case .saving(let entry), .logged(let entry), .kept(let entry), .removing(let entry),
             .removed(let entry), .notRemoved(let entry), .failed(let entry): entry
        }
        let expected = offers ? entry : nil

        let actual = state.taggable

        #expect(actual == expected)
    }
}
