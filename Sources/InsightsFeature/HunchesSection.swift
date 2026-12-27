import Announcements
import DesignSystem
import Hunches
import MigraineLog
import MigraineRiskService
import os
import SwiftUI

// One section under every kind's, rather than one under each: a hunch about every kind counts all
// their episodes together, which no one kind's section holds, and the person's own rules read apart
// from what Headfront found, so the two don't blur. The kind picker narrows it as it does the rest.
// Closed until opened, with its count, as the screen's other closed sections are: the hunches are
// the person's own rules, which they open to check, not what the screen leads with.
/// The person's hunches under "Your hunches (N)", closed until opened: a card for each about the
/// kinds shown, the builder or the button that opens it, and, once one is kept, the switch that
/// tells the person when one holds.
///
/// A hunch kept is said so in its card, or over the button while no card shows it, and one deleted
/// where its card was, until the person's next action here; when the insights couldn't be worked out
/// again after it, those words say they are out of date, and the card of a hunch deleted offers nothing
/// more until they are. VoiceOver says those words too, that a
/// hunch wasn't kept or deleted, and where turning the switch on left it.
struct HunchesSection: View {
    // RemoteLogging never sends the category "OnDevice", at any level: the switch this logs about
    // shows only once the person keeps a hunch.
    private static let logger = Logger(subsystem: "InsightsFeature", category: "OnDevice")
    /// The hunches, checked, or that they couldn't be read.
    let shown: HunchesShown
    /// The kinds a new hunch is about, which the kind picker shows.
    let kinds: PainKindFilter
    /// The units and the calendar the hunches are written in.
    let units: InsightUnits
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    /// The screen's model, which keeps and removes hunches and holds the switch's preference.
    let model: InsightsModel
    /// The language the screen writes in, which the refresh after a change is for.
    let locale: Locale
    // The screen's own: SwiftUI builds this section from its `body`, outside any container.
    /// Has VoiceOver say what keeping or deleting a hunch, or turning the switch on, ended in.
    let announcements: AnnouncementService
    /// Where the builder stands, the screen's.
    @Binding var editing: HunchEditing
    /// Where deleting a hunch stands, the screen's.
    @Binding var removal: HunchRemoval
    /// Where the notification's switch stands, the screen's.
    @Binding var alertStep: HunchAlertStep
    /// Whether the section is open, the screen's.
    @Binding var isOpen: Bool

    var body: some View {
        SectionDisclosure(title: title, isOpen: $isOpen, identifier: "hunches") {
            // After a card below, unless none it could follow shows.
            if case .removed(let previous) = removal, !shows(previous) {
                removedNote
            }
            switch shown {
            case .unreadable:
                sentence(InsightsCopy.hunchesUnreadable)
            case .checked(_, let forecastRead):
                if hunches.isEmpty, !editing.isOpen {
                    sentence(InsightsCopy.hunchesIntro)
                }
                ForEach(hunches, id: \.hunch.id) { insight in
                    HunchCard(
                        insight: insight,
                        forecastRead: forecastRead,
                        units: units,
                        removal: removal,
                        isSaving: editing.isSaving,
                        isJustKept: editing.kept == insight.hunch.id,
                        isOutOfDate: editing.isOutOfDate,
                        isRemoved: model.removedHunches.contains(insight.hunch.id)
                    ) {
                        open(HunchDraft(editing: insight.hunch, units: units))
                    } remove: { step in
                        editing.putAwayConfirmation()
                        removal = step
                    }
                    if removal == .removed(after: insight.hunch.id) {
                        removedNote
                    }
                }
            }
            if editing.isOpen {
                HunchBuilder(editing: $editing, units: units, announcements: announcements)
            } else {
                if let kept = editing.kept, !shows(kept) {
                    HunchKeptNote(isOutOfDate: editing.isOutOfDate)
                        // Its card's identifier, which the screen scrolls to.
                        .id(kept)
                }
                Button(InsightsCopy.checkAHunch) {
                    open(HunchDraft(kinds: kinds, units: units))
                }
                .buttonStyle(.compact)
                .accessibilityHint(InsightsCopy.checkAHunchHint)
                .accessibilityIdentifier("checkAHunch")
            }
            if case .checked(let all, _) = shown, !all.isEmpty {
                HunchAlertRow(isOn: alertStep.isOn) {
                    editing.putAwayConfirmation()
                    removal.putAwayOutcome()
                    if alertStep.isOn {
                        model.turnOffHunchNotification()
                        alertStep = .off
                    } else {
                        alertStep = .asking
                    }
                }
                .disabled(alertStep == .asking)
                Text(InsightsCopy.hunchAlertWords(alertStep, deviceName: deviceName))
                    .font(.bodyRegular)
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hunchAlertStatus")
                    .leadingReadableWidth()
            }
        }
        .task(id: editing) { await keepWhenSaving() }
        .task(id: removal) { await removeWhenRemoving() }
        .task(id: alertStep) { await askWhenTurnedOn() }
    }

    /// The heading, with how many hunches show: "Your hunches (2)"; without a count when they can't
    /// be read.
    private var title: String {
        switch shown {
        case .unreadable: InsightsCopy.hunchesHeading
        case .checked: InsightsCopy.counted(InsightsCopy.hunchesHeading, hunches.count)
        }
    }

    /// The hunches whose cards show: those about the kinds shown, none while they can't be read.
    private var hunches: [HunchInsight] {
        switch shown {
        case .unreadable: []
        case .checked(let all, _): all.filter { kinds.showsHunch(about: $0.hunch.kinds) }
        }
    }

    /// Whether the card of the hunch with the identifier `id` shows.
    private func shows(_ id: UUID?) -> Bool {
        hunches.contains { $0.hunch.id == id }
    }

    /// That a hunch was deleted.
    private var removedNote: some View {
        SavedNote(InsightsCopy.hunchRemoved)
            .accessibilityIdentifier("hunchRemoved")
    }

    /// Opens the builder on `draft`, putting away what the last action ended in.
    private func open(_ draft: HunchDraft) {
        removal.putAwayOutcome()
        editing = .editing(draft, problem: nil)
    }

    // The section says one thing was done at a time, so the end of one action puts the last one's
    // away: a delete can still run while another hunch is saved.
    /// Keeps the hunch being saved, closing the builder and saying so, or says it wasn't saved.
    private func keepWhenSaving() async {
        guard case .saving(let draft, let hunch) = editing else { return }
        let write = await model.keep(hunch, locale: locale)
        // The builder may have closed meanwhile: only the save still showing answers.
        guard editing == .saving(draft, hunch) else { return }
        let words: String
        switch write {
        case .failed:
            editing = .editing(draft, problem: .notSaved)
            words = InsightsCopy.problem(.notSaved)
        case .done:
            removal.putAwayConfirmation()
            editing = .kept(hunch.id)
            words = InsightsCopy.hunchKept
        case .doneOutOfDate:
            removal.putAwayConfirmation()
            editing = .keptOutOfDate(hunch.id)
            words = InsightsCopy.hunchKeptOutOfDate
        }
        guard !Task.isCancelled else { return }
        announcements.announce(words)
    }

    /// Removes the hunch being removed and says so where its card was, or says it wasn't.
    private func removeWhenRemoving() async {
        guard case .removing(let id) = removal else { return }
        // Read before the removal, which takes the card away.
        let ids = hunches.map(\.hunch.id)
        let previous = ids.firstIndex(of: id).flatMap { $0 > 0 ? ids[$0 - 1] : nil }
        let write = await model.remove(id, locale: locale)
        guard removal == .removing(id) else { return }
        let words: String
        switch write {
        case .failed:
            removal = .notRemoved(id)
            words = InsightsCopy.hunchNotRemoved
        case .done:
            editing.putAwayConfirmation()
            removal = .removed(after: previous)
            words = InsightsCopy.hunchRemoved
        case .doneOutOfDate:
            editing.putAwayConfirmation()
            removal = .removedOutOfDate(id)
            words = InsightsCopy.hunchRemovedOutOfDate
        }
        guard !Task.isCancelled else { return }
        announcements.announce(words)
    }

    /// Asks to allow notifications once the switch is turned on, and says where that left it.
    private func askWhenTurnedOn() async {
        guard alertStep == .asking else { return }
        do {
            let permission = try await model.turnOnHunchNotification().execute()
            guard !Task.isCancelled else { return }
            let answered = permission == .allowed ? HunchAlertStep.on : .refused
            alertStep = answered
            announcements.announce(InsightsCopy.hunchAlertWords(answered, deviceName: deviceName))
        } catch {
            // Only cancellation is thrown: the screen went away meanwhile, and the pick is kept.
            Self.logger.debug("HunchesSection: asking for notifications was cancelled")
        }
    }

    private func sentence(_ words: String) -> some View {
        Text(words)
            .font(.bodyRegular)
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .leadingReadableWidth()
    }
}

extension PainKindFilter {
    /// Whether the section, showing these kinds, shows a hunch about `hunchKinds`: every hunch under
    /// every kind, else those about every kind or this one.
    fileprivate func showsHunch(about hunchKinds: PainKindFilter) -> Bool {
        switch self {
        case .all: true
        case .only: hunchKinds == .all || hunchKinds == self
        }
    }
}
