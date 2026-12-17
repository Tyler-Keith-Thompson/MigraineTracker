import Foundation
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
/// What the home screen's migraine risk shows: the latest risk the service worked out, and where
/// the offer to notify the person of a high risk stands.
///
/// Until the person has logged five migraines the risk says a general rule decides, and what the
/// rule is. Under the first risk shown, while the person hasn't been asked, a button offers a
/// notification when the risk turns high. The system asks once it is tapped, and the offer goes
/// whatever the answer: refusing leaves the rest of the screen as it was.
@MainActor
@Observable
final class MigraineRiskModel {
    // The risk is worked out apart from the readings and the log, and shows whatever either is
    // doing. The offer is apart from the risk, as a new risk leaves the person's answer as it was.
    /// The latest risk, or that the first is being worked out.
    private(set) var state = MigraineRiskState.waiting
    /// Where the offer of a notification stands.
    private(set) var offer = NotificationOffer.unread
    /// How many times the person has changed the migraine log on the screen; each change works the
    /// risk out again, as it changes the count the model is fitted for.
    private(set) var logChanges = 0

    /// The risk for a person who reads pressure in `unit`, or nothing while the first is worked out.
    ///
    /// - Parameters:
    ///   - unit: The unit the general rule's drop is written in.
    ///   - locale: The language and region the numbers are written for.
    /// - Returns: The view of the risk, with the offer under it while it shows.
    func view(in unit: PressureUnit, locale: Locale) -> MigraineRiskView? {
        label(in: unit, locale: locale).map { label in
            MigraineRiskView(label: label, offer: shownOffer) { [weak self] in
                self?.offer = .asking
            }
        }
    }

    /// Notes that the person logged or removed a migraine, which works the risk out again.
    func logChanged() {
        logChanges += 1
    }

    /// Shows each risk `riskService` works out, from the one it works out now, until the task ends.
    ///
    /// - Parameter riskService: The service that works out the risk.
    func followRisk(from riskService: MigraineRiskService) async {
        for await assessment in riskService.risks() {
            guard !Task.isCancelled else { return }
            state = MigraineRiskState(assessment)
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
    /// What the risk shows and speaks, or nil while the first is worked out.
    fileprivate func label(in unit: PressureUnit, locale: Locale) -> MigraineRiskLabel? {
        switch state {
        case .waiting: nil
        case .risk(let risk): MigraineRiskLabel(risk, in: unit, locale: locale)
        case .noRecentWeather: .noRecentWeather
        case .unavailable: .unavailable
        }
    }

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
    /// Keeps `model` up to date from `riskService`: its risk from when the view appears and after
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
