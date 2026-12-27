import Announcements
import Clocks
import DesignSystem
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Observation
import PressureUnits
import RiskWords
import SwiftUI

// A class the home screen's model holds rather than state of the screen's own: ViewInspector reads a
// view's `@State` only at its initial value, so the view tests, which inspect a copy of the screen,
// would never see a risk the screen's tasks wrote into its own state; the copy holds the same model,
// and so sees what it holds now. Kept in HomeModel, so the risks shown outlive the screen. Main
// actor, as the screen is: every change comes from the screen's tasks or a tap. It takes the
// service from the screen, which injects it, rather than injecting it a second time.
/// What the home screen's risk shows: the latest risks of each kind the service worked out, and where
/// the offer to notify the person of a high risk stands.
///
/// The risk of the person's main kind of pain shows as a badge, with how the weather around now
/// compares with their episodes' in a line under it; until they have logged their first there is no
/// risk, and the section says to log it. In the screen's details, a line for each other kind they
/// have logged gives its level, or how many more of it to log. Under the first risk shown of any
/// kind, while the person hasn't been asked and hasn't dismissed it, a row offers a notification when
/// a risk turns high. The system asks once it is tapped, and what the person answered shows in the
/// offer's place until they leave the screen; when the system couldn't ask, the offer stays and says so.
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
    /// Whether the risks shown are being worked out again and it has taken longer than
    /// ``updatingDelay``.
    private(set) var isUpdating = false
    /// How many follows of the risk were started; the latest is the one that says it is updating.
    @ObservationIgnored private var followsStarted = 0

    // Two seconds, as the insights screen waits: a risk that comes sooner replaces the one shown
    // before a line about it would be read.
    /// How long working the risks out again runs before the section says it is updating.
    static let updatingDelay = Duration.seconds(2)

    /// A model with no risk yet; made off the main actor, by the container that keeps it.
    nonisolated init() { }

    /// The risk of `mainKind`, or what it waits for, or nothing while the first risks are worked out.
    ///
    /// - Parameters:
    ///   - mainKind: The kind the person logs most, whose risk the badge shows.
    ///   - unit: The unit pressures show in.
    ///   - locale: The language and region the numbers are written for.
    ///   - dismissal: Where a dismissal of the offer is kept.
    ///   - inFull: Whether the reason is told in full, as a regular width shows it with no details to
    ///     open, rather than in a line.
    /// - Returns: The view of the risk, with the offer under it while it shows.
    func view(
        mainKind: PainKind,
        unit: PressureUnit,
        locale: Locale,
        dismissal: NotificationOfferDismissal,
        inFull: Bool
    ) -> MigraineRiskView? {
        guard let details = details(mainKind: mainKind, unit: unit, locale: locale) else { return nil }
        return MigraineRiskView(
            label: details.label,
            kind: mainKind,
            offerNamesAKind: details.others.isEmpty,
            offer: shownOffer,
            isUpdating: isUpdating,
            inFull: inFull
        ) { [weak self] in
            self?.offer = .asking
        } dismiss: { [weak self] in
            dismissal.dismiss()
            self?.offer = .answered
        }
    }

    /// The risk of `mainKind` and a line for each other kind logged, as the screen's details tell
    /// them, or `nil` while the first risks are worked out.
    ///
    /// - Parameters:
    ///   - mainKind: The kind the person logs most.
    ///   - unit: The unit pressures show in.
    ///   - locale: The language and region the numbers are written for.
    func details(mainKind: PainKind, unit: PressureUnit, locale: Locale) -> RiskDetails? {
        guard case .assessed(let assessments) = state else { return nil }
        let main = mainKind.category
        let others = assessments.byKind
            .filter { $0.key != main }
            .sorted { $0.key < $1.key }
            .map { KindRiskLabel($0.value, of: $0.key.kind) }
        return RiskDetails(
            label: MigraineRiskLabel(assessments.assessment(of: main), of: main.kind, unit: unit, locale: locale),
            others: others
        )
    }

    /// Notes that the person logged or removed an entry, which works the risks out again.
    func logChanged() {
        logChanges += 1
    }

    // The risks shown stay while the service works them out again: it gives the last ones at once
    // when nothing changed, and a line says it is updating only once that runs past the delay.
    // Numbered, so only the latest follow sets or clears the line: a follow the screen cancelled for
    // a log change, or one of a screen going away while the next appears, ends after the next began.
    /// Shows the risks `riskService` works out, from the ones it works out now, until the task ends,
    /// saying it is updating over the risks shown once the first takes ``updatingDelay`` on `clock`.
    ///
    /// - Parameters:
    ///   - riskService: The service that works out the risks.
    ///   - clock: The clock the delay is timed on.
    func followRisk(from riskService: MigraineRiskService, clock: AnyClock<Duration>) async {
        followsStarted += 1
        let follow = followsStarted
        let updating = Task { [weak self] in
            guard (try? await clock.sleep(for: Self.updatingDelay)) != nil, let self else { return }
            guard followsStarted == follow, state != .waiting else { return }
            isUpdating = true
        }
        defer {
            updating.cancel()
            if followsStarted == follow {
                isUpdating = false
            }
        }
        for await assessments in riskService.risks() {
            updating.cancel()
            guard !Task.isCancelled, followsStarted == follow else { return }
            isUpdating = false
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
    ///   - dismissal: Whether the person dismissed the offer before, which keeps it from showing.
    ///   - deviceName: What the words call this device.
    ///   - announcements: Has VoiceOver say what became of the tap, in the words that show.
    func advance(
        from current: NotificationOffer,
        with riskService: MigraineRiskService,
        dismissal: NotificationOfferDismissal,
        deviceName: String,
        announcements: AnnouncementService
    ) async {
        switch current {
        case .reading:
            guard !dismissal.isDismissed else {
                offer = .answered
                return
            }
            let permission = try? await riskService.notificationPermission().execute()
            guard !Task.isCancelled else { return }
            offer = permission == .undecided ? .offered : .answered
        case .asking:
            // Failing or left undecided, the question can be asked again, so the offer stays.
            let permission = try? await riskService.requestNotificationPermission().execute()
            guard !Task.isCancelled else { return }
            offer = switch permission {
            case .allowed: .allowed
            case .denied: .refused(deviceName: deviceName)
            case .undecided, nil: .failed
            }
            if let words = offer.words { announcements.announce(words) }
        case .unread, .offered, .allowed, .refused, .failed, .answered:
            return
        }
    }

    /// Puts away what the offer says of the person's answer, as the screen goes away.
    func screenLeft() {
        offer = offer.afterLeaving
    }
}

extension MigraineRiskModel {
    /// What shows of the offer of a notification under the risk.
    fileprivate var shownOffer: MigraineRiskView.Offer {
        guard state.showsRisk else { return .none }
        let words = offer.words ?? ""
        switch offer {
        case .offered: return .shown
        case .asking: return .asking
        case .allowed: return .allowed(words)
        case .refused: return .refused(words)
        case .failed: return .failed(words)
        case .unread, .reading, .answered: return .none
        }
    }
}

extension View {
    /// Keeps `model` up to date from `riskService`: its risks from when the view appears and after
    /// each change to the log, and its offer as the permission is read and asked for, putting away what
    /// it says of the answer as the view goes away.
    ///
    /// - Parameters:
    ///   - model: The model to keep up to date.
    ///   - riskService: The service that works out the risk and holds the permission.
    ///   - dismissal: Whether the person dismissed the offer of a notification.
    ///   - clock: The clock the wait before saying it is updating is timed on.
    ///   - announcements: Has VoiceOver say what became of a tap on the offer.
    /// - Returns: The view, with the tasks that do it.
    func followingMigraineRisk(
        _ model: MigraineRiskModel,
        from riskService: MigraineRiskService,
        dismissal: NotificationOfferDismissal,
        clock: AnyClock<Duration>,
        announcements: AnnouncementService
    ) -> some View {
        modifier(MigraineRiskFollowing(
            model: model, riskService: riskService, dismissal: dismissal, clock: clock, announcements: announcements
        ))
    }
}

// A modifier rather than the tasks alone, to read what the words call the device from the environment.
/// Keeps the model of the risk up to date while the view it is on shows.
private struct MigraineRiskFollowing: ViewModifier {
    let model: MigraineRiskModel
    let riskService: MigraineRiskService
    let dismissal: NotificationOfferDismissal
    let clock: AnyClock<Duration>
    let announcements: AnnouncementService
    @Environment(\.deviceName) private var deviceName

    func body(content: Content) -> some View {
        content
            .task(id: model.logChanges) {
                await model.followRisk(from: riskService, clock: clock)
            }
            .task(id: model.offer) {
                await model.advance(
                    from: model.offer, with: riskService, dismissal: dismissal, deviceName: deviceName, announcements: announcements
                )
            }
            .onDisappear { model.screenLeft() }
    }
}

/// The risks as the home screen's details tell them: the main kind's, and a line for each other kind
/// logged, in kind order.
struct RiskDetails: Equatable {
    /// The main kind's risk.
    let label: MigraineRiskLabel
    /// A line for each other kind logged.
    let others: [KindRiskLabel]
}
