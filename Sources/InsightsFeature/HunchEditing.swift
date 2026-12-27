import Foundation
import Hunches

/// Where the hunch builder stands: closed, being written, being kept, or closed over a hunch just kept.
enum HunchEditing: Hashable {
    /// Closed: the section offers to check a hunch.
    case closed
    /// Open, with what is written, and why the last try to keep it didn't, if it didn't.
    case editing(HunchDraft, problem: HunchProblem?)
    /// Keeping `hunch`, made from the draft, which shows meanwhile.
    case saving(HunchDraft, Hunch)
    /// Closed again, the hunch with this identifier kept; the section says so.
    case kept(UUID)
    /// Closed again, the hunch with this identifier kept, but the insights shown are from before it;
    /// the section says both.
    case keptOutOfDate(UUID)

    /// What is written, or `nil` while closed.
    var draft: HunchDraft? {
        switch self {
        case .closed, .kept, .keptOutOfDate: nil
        case .editing(let draft, _), .saving(let draft, _): draft
        }
    }

    /// Whether the builder is open.
    var isOpen: Bool {
        draft != nil
    }

    /// Whether a hunch is being kept.
    var isSaving: Bool {
        if case .saving = self { true } else { false }
    }

    /// The hunch the section says was kept, or `nil`.
    var kept: UUID? {
        switch self {
        case .kept(let id), .keptOutOfDate(let id): id
        case .closed, .editing, .saving: nil
        }
    }

    /// Whether the insights couldn't be worked out again after the hunch was kept.
    var isOutOfDate: Bool {
        if case .keptOutOfDate = self { true } else { false }
    }

    /// Puts away that a hunch was kept, as the person does something else or another action ends.
    mutating func putAwayConfirmation() {
        if kept != nil {
            self = .closed
        }
    }
}

/// Where deleting a hunch stands: nothing asked, asking to be sure, deleting, deleted, or a delete that
/// failed.
enum HunchRemoval: Hashable {
    /// Nothing asked.
    case idle
    /// Asking whether to delete the hunch with this identifier.
    case confirming(UUID)
    /// Deleting the hunch with this identifier.
    case removing(UUID)
    // By the card before it rather than its place in the list, which the kinds shown change.
    /// Deleted; the section says so after the card of the hunch with this identifier, or before every
    /// card when it was the first.
    case removed(after: UUID?)
    /// The hunch with this identifier was deleted, but the insights shown are from before that, its
    /// card among them; the card says both.
    case removedOutOfDate(UUID)
    /// Deleting the hunch with this identifier failed.
    case notRemoved(UUID)

    /// Whether a hunch is being deleted.
    var isRemoving: Bool {
        if case .removing = self { true } else { false }
    }

    /// Puts away that a hunch was deleted, as another action ends.
    mutating func putAwayConfirmation() {
        switch self {
        case .removed, .removedOutOfDate: self = .idle
        case .idle, .confirming, .removing, .notRemoved: break
        }
    }

    /// Puts away what the last delete ended in, done or failed, as the person does something else.
    mutating func putAwayOutcome() {
        putAwayConfirmation()
        if case .notRemoved = self {
            self = .idle
        }
    }
}

/// Where the hunch notification's switch stands.
enum HunchAlertStep: Hashable {
    /// Off: no notification goes out.
    case off
    /// Turned on, while the system asks to allow notifications.
    case asking
    /// On, and notifications are allowed.
    case on
    /// On, but the person refused notifications, or the system couldn't tell.
    case refused

    // On at launch reads as on: the permission is the system's, and the risk service checks it each
    // time a notification would go out.
    /// Where the switch starts: on when the person turned it on, off otherwise.
    init(isOn: Bool) {
        self = isOn ? .on : .off
    }

    /// Whether the switch shows on.
    var isOn: Bool {
        self != .off
    }
}
