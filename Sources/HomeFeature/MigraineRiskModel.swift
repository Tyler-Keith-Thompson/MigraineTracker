import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Observation
import PressureUnits
import SwiftUI

// A class the home screen holds rather than state of its own: ViewInspector reads a view's `@State`
// only at its initial value, so the view tests, which inspect a copy of the screen, would never see
// a risk the screen's tasks wrote into its own state; the copy holds the same model, and so sees what
// it holds now. Main actor, as the screen is: every change comes from the screen's tasks or a tap.
// It takes the service from the screen, which injects it, rather than injecting it a second time.
/// What the home screen's risk shows: the latest risks of each kind the service worked out, and where
/// the offer to notify the person of a high risk stands.
///
/// The risk of the person's main kind of pain shows in large type, with how the weather around now
/// compares with their episodes' under it; until they have logged their first there is no risk, and
/// the section says to log it. Under it, a smaller line for each
/// other kind they have logged gives its level, or how many more of it to log. Under the first risk
/// shown of any kind, while the person hasn't been asked, a button offers a notification when a risk
/// turns high. The system asks once it is tapped, and the offer goes whatever the answer: refusing
/// leaves the rest of the screen as it was.
@MainActor
@Observable
final class MigraineRiskModel {
    // The risk is worked out apart from the readings and the log, and shows whatever either is
    // doing. The offer is apart from the risk, as a new risk leaves the person's answer as it was.
    /// The latest risks, or that the first are being worked out.
    private(set) var state = MigraineRiskState.waiting
    /// Where the offer of a notification stands.
    private(set) var offer = NotificationOffer.unread
    /// How many times the person has changed the migraine log on the screen; each change works the
    /// risk out again, as it changes the count the model is fitted for.
    private(set) var logChanges = 0

    /// The risk of `mainKind`, or what it waits for, with a line for each other kind logged under
    /// it, or nothing while the first risks are worked out.
    ///
    /// - Parameters:
    ///   - mainKind: The kind the person logs most, whose risk shows in large type.
    ///   - unit: The unit pressures show in.
    ///   - locale: The language and region the numbers are written for.
    /// - Returns: The view of the risks, with the offer under them while it shows.
    func view(mainKind: PainKind, unit: PressureUnit, locale: Locale) -> MigraineRiskView? {
        guard case .assessed(let assessments) = state else { return nil }
        let main = mainKind.category
        let others = assessments.byKind
            .filter { $0.key != main }
            .sorted { $0.key < $1.key }
            .map { KindRiskLabel($0.value, of: $0.key.kind) }
        return MigraineRiskView(
            label: MigraineRiskLabel(assessments.assessment(of: main), of: main.kind, unit: unit, locale: locale),
            others: others,
            kind: main.kind,
            offer: shownOffer
        ) { [weak self] in
            self?.offer = .asking
        }
    }

    /// Notes that the person logged or removed an entry, which works the risks out again.
    func logChanged() {
        logChanges += 1
    }

    /// Shows the risks `riskService` works out, from the ones it works out now, until the task ends.
    ///
    /// - Parameter riskService: The service that works out the risks.
    func followRisk(from riskService: MigraineRiskService) async {
        for await assessments in riskService.risks() {
            guard !Task.isCancelled else { return }
            state = .assessed(assessments)
            // The permission is read once a risk shows, where the offer would go.
            if state.showsRisk, offer == .unread {
                offer = .reading
            }
        }
    }

    /// Does what `current` waits on: reading the permission, or asking for it after a tap.
    ///
    /// - Parameters:
    ///   - current: The offer the task was started for.
    ///   - riskService: The service that reads and asks for the permission.
    func advance(from current: NotificationOffer, with riskService: MigraineRiskService) async {
        switch current {
        case .reading:
            let permission = try? await riskService.notificationPermission().execute()
            guard !Task.isCancelled else { return }
            offer = permission == .undecided ? .offered : .answered
        case .asking:
            // Whatever the answer, the offer goes: refusing leaves everything else as it was.
            _ = try? await riskService.requestNotificationPermission().execute()
            guard !Task.isCancelled else { return }
            offer = .answered
        case .unread, .offered, .answered:
            return
        }
    }
}

extension MigraineRiskModel {
    /// Whether the offer of a notification shows under the risk.
    fileprivate var shownOffer: MigraineRiskView.Offer {
        guard state.showsRisk else { return .none }
        switch offer {
        case .offered: return .shown
        case .asking: return .asking
        case .unread, .reading, .answered: return .none
        }
    }
}

extension View {
    /// Keeps `model` up to date from `riskService`: its risks from when the view appears and after
    /// each change to the log, and its offer as the permission is read and asked for.
    ///
    /// - Parameters:
    ///   - model: The model to keep up to date.
    ///   - riskService: The service that works out the risk and holds the permission.
    /// - Returns: The view, with the tasks that do it.
    func followingMigraineRisk(_ model: MigraineRiskModel, from riskService: MigraineRiskService) -> some View {
        task(id: model.logChanges) {
            await model.followRisk(from: riskService)
        }
        .task(id: model.offer) {
            await model.advance(from: model.offer, with: riskService)
        }
    }
}
