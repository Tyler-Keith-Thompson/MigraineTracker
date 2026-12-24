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
            switch shown {
            case .unreadable:
                sentence(InsightsCopy.hunchesUnreadable)
            case .checked(let all, let forecastRead):
                let hunches = all.filter { kinds.showsHunch(about: $0.hunch.kinds) }
                if hunches.isEmpty, editing == .closed {
                    sentence(InsightsCopy.hunchesIntro)
                }
                ForEach(hunches, id: \.hunch.id) { insight in
                    HunchCard(insight: insight, forecastRead: forecastRead, units: units, removal: removal) {
                        editing = .editing(HunchDraft(editing: insight.hunch, units: units), problem: nil)
                    } remove: { step in
                        removal = step
                    }
                }
            }
            if editing == .closed {
                Button(InsightsCopy.checkAHunch) {
                    editing = .editing(HunchDraft(kinds: kinds, units: units), problem: nil)
                }
                .buttonStyle(.compact)
                .accessibilityHint(InsightsCopy.checkAHunchHint)
                .accessibilityIdentifier("checkAHunch")
            } else {
                HunchBuilder(editing: $editing, units: units)
            }
            if case .checked(let all, _) = shown, !all.isEmpty {
                HunchAlertRow(isOn: alertStep.isOn) {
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
        case .checked(let all, _): InsightsCopy.counted(InsightsCopy.hunchesHeading, all.count { kinds.showsHunch(about: $0.hunch.kinds) })
        }
    }

    /// Keeps the hunch being saved, closing the builder, or says it wasn't saved.
    private func keepWhenSaving() async {
        guard case .saving(let draft, let hunch) = editing else { return }
        let kept = await model.keep(hunch, locale: locale)
        // The builder may have closed meanwhile: only the save still showing answers.
        guard editing == .saving(draft, hunch) else { return }
        editing = kept ? .closed : .editing(draft, problem: .notSaved)
    }

    /// Removes the hunch being removed, or says it wasn't.
    private func removeWhenRemoving() async {
        guard case .removing(let id) = removal else { return }
        let removed = await model.remove(id, locale: locale)
        guard removal == .removing(id) else { return }
        removal = removed ? .idle : .notRemoved(id)
    }

    /// Asks to allow notifications once the switch is turned on.
    private func askWhenTurnedOn() async {
        guard alertStep == .asking else { return }
        do {
            let permission = try await model.turnOnHunchNotification().execute()
            guard !Task.isCancelled else { return }
            alertStep = permission == .allowed ? .on : .refused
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
